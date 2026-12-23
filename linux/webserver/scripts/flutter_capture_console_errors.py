#!/usr/bin/env python3
"""Comprehensive E2E test suite for Flutter web apps using Playwright."""

import argparse
import collections
import contextlib
import functools
import http.server
import os
import sys
import threading
import time
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import Error as PlaywrightError
from playwright.sync_api import Page, Request, Response, sync_playwright


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Run Flutter web browser smoke tests against a local build."
    )
    parser.add_argument(
        "--build-dir",
        default="build/web",
        help="The build to serve, with every extension-less path answered by index.html as nginx and the .htaccess do",
    )
    parser.add_argument(
        "--port",
        type=int,
        default=8080,
        help="Port for the temporary HTTP server",
    )
    parser.add_argument(
        "--engine",
        choices=("chromium", "firefox"),
        default="chromium",
        help="The browser to drive: Chromium through --chromium-bin, or Playwright's own Firefox build",
    )
    parser.add_argument(
        "--chromium-bin",
        default=str(
            Path.home() / ".local/share/flatpak/exports/bin/org.chromium.Chromium"
        ),
        help="Path to the Chromium binary used by Playwright",
    )
    parser.add_argument(
        "--route",
        action="append",
        dest="routes",
        metavar="PATH",
        help="a route to open and expect to stay on; repeat it (default: jotrockenmitlocken's five)",
    )
    parser.add_argument(
        "--forbid-host",
        action="append",
        dest="forbidden_hosts",
        default=[],
        metavar="SUFFIX",
        help="fail when the page requests this host or a subdomain of it, e.g. gstatic.com; repeat it",
    )
    parser.add_argument(
        "--expect-error",
        action="append",
        dest="expected_errors",
        default=[],
        metavar="TEXT",
        help="a console error that holds this text does not fail the run, e.g. a service this server lacks; repeat it",
    )
    parser.add_argument(
        "--screenshot-path",
        default="/tmp/flutter_web_screenshot.png",
        help="Where to write the captured screenshot",
    )
    return parser.parse_args()


class SpaHandler(http.server.SimpleHTTPRequestHandler):
    """Serves the build; an extension-less path that is no file gets index.html."""

    def translate_path(self, path: str) -> str:
        translated = super().translate_path(path)
        if not os.path.exists(translated) and "." not in os.path.basename(translated):
            return os.path.join(self.directory, "index.html")
        return translated

    def log_message(self, format: str, *args: object) -> None:
        pass


class E2ETestSuite:
    routes: list[str]
    forbidden_hosts: list[str]
    expected_errors: list[str]
    third_party: collections.Counter[str]
    third_party_urls: set[str]
    http_errors: set[str]
    open_requests: set[Request]
    build_dir: Path
    port: int
    chromium_bin: str
    engine: str
    screenshot_path: str
    results: dict[str, int]
    console_logs: list[dict[str, str]]
    page_errors: list[str]
    failures: list[str]

    def __init__(
        self,
        *,
        build_dir: Path,
        port: int,
        chromium_bin: str,
        screenshot_path: str,
        engine: str = "chromium",
        routes: list[str] | None = None,
        forbidden_hosts: list[str] | None = None,
        expected_errors: list[str] | None = None,
    ) -> None:
        self.routes = routes or []
        self.forbidden_hosts = forbidden_hosts or []
        self.expected_errors = expected_errors or []
        self.third_party = collections.Counter()
        self.third_party_urls = set()
        self.http_errors = set()
        self.open_requests = set()
        self.build_dir = build_dir
        self.port = port
        self.chromium_bin = chromium_bin
        self.engine = engine
        self.screenshot_path = screenshot_path
        self.results = {"passed": 0, "failed": 0, "skipped": 0, "warnings": 0}
        self.console_logs = []
        self.page_errors = []
        self.failures = []

    def log_pass(self, test_name: str) -> None:
        self.results["passed"] += 1
        print(f"  ✅ {test_name}")

    def log_fail(self, test_name: str, reason: str = "") -> None:
        self.results["failed"] += 1
        msg = f"  ❌ {test_name}"
        if reason:
            msg += f" - {reason}"
        print(msg)
        self.failures.append(f"{test_name}: {reason}")

    def log_warn(self, test_name: str, reason: str = "") -> None:
        self.results["warnings"] += 1
        msg = f"  ⚠️  {test_name}"
        if reason:
            msg += f" - {reason}"
        print(msg)

    def log_skip(self, test_name: str, reason: str = "") -> None:
        self.results["skipped"] += 1
        print(f"  ⏭️  {test_name} - {reason}")

    def setup_page(self, page: Page) -> None:
        page.on(
            "console",
            lambda msg: self.console_logs.append({"type": msg.type, "text": msg.text}),
        )
        page.on("pageerror", lambda err: self.page_errors.append(str(err)))
        page.on("request", self.record_request)
        page.on("request", lambda request: self.open_requests.add(request))
        page.on("requestfinished", lambda request: self.open_requests.discard(request))
        page.on("requestfailed", lambda request: self.open_requests.discard(request))
        page.on("response", self.record_response)

    def record_request(self, request: Request) -> None:
        parts = urlsplit(request.url)
        hostname = parts.hostname
        if (parts.scheme in ("http", "https") and hostname is not None
                and hostname not in ("localhost", "127.0.0.1")):
            self.third_party[hostname] += 1
            self.third_party_urls.add(request.url.split("?")[0])

    def record_response(self, response: Response) -> None:
        if response.status >= 400:
            self.http_errors.add(f"{response.status} {response.url}")

    def report_network(self) -> bool:
        """Every host besides the served build, and the forbidden ones among them; True when one was contacted."""
        print("\n🌐 Network")
        for url in sorted(self.http_errors):
            print(f"  ℹ️  HTTP {url}")
        if not self.third_party:
            print("  ✅ No third-party host contacted")
        for host, count in sorted(self.third_party.items()):
            print(f"  ℹ️  third-party host {host}: {count} request(s)")
        for url in sorted(self.third_party_urls):
            print(f"      {url}")
        forbidden = [
            host for host in self.third_party
            if any(host == suffix or host.endswith("." + suffix) for suffix in self.forbidden_hosts)
        ]
        for host in sorted(forbidden):
            self.log_fail("Forbidden host contacted", host)
        return bool(forbidden)

    def open_page(self, page: Page, url: str, timeout: float) -> None:
        """Leaves the last page only once it has loaded: Firefox reports a download that the change cuts off as an error."""
        if page.url != "about:blank":
            self.wait_until_quiet(page)
        self.open_requests.clear()
        page.goto(url, wait_until="domcontentloaded", timeout=timeout)

    def wait_until_quiet(self, page: Page, attempts: int = 60) -> None:
        """Twice in a row no request is open and the page has read what it got; gives up after the attempts."""
        quiet = 0
        with contextlib.suppress(PlaywrightError):
            page.wait_for_selector("flt-glass-pane, flt-renderer", state="attached", timeout=30000)
            for _ in range(attempts):
                page.wait_for_timeout(500)
                page.evaluate("() => new Promise((done) => requestIdleCallback(done, {timeout: 5000}))")
                quiet = 0 if self.open_requests else quiet + 1
                if quiet == 2:
                    return

    def wait_for_flutter(self, page: Page, timeout: float = 30000) -> None:
        page.wait_for_function(
            """
            () => document.querySelector('flt-glass-pane') !== null ||
                  document.querySelector('flt-renderer') !== null ||
                  document.body.innerHTML.length > 1000
            """,
            timeout=timeout,
        )

    def test_navigation(self, page: Page, base_url: str) -> None:
        print("\n📍 Navigation & Routing Tests")
        routes = [(route, route) for route in self.routes] if self.routes else [
            ("/", "Landing page"),
            ("/aboutMe", "About Me page"),
            ("/data", "Data page"),
            ("/documents", "Documents page"),
            ("/error404", "Error page"),
        ]

        for route, name in routes:
            try:
                self.open_page(page, f"{base_url}{route}", timeout=15000)
                time.sleep(2)
                current_url = page.url
                if route in current_url or (route == "/" and current_url.rstrip("/") == base_url):
                    self.log_pass(f"Navigate to {name} ({route})")
                else:
                    self.log_fail(f"Navigate to {name} ({route})", f"URL is {current_url}")
            except PlaywrightError as exc:
                self.log_fail(f"Navigate to {name} ({route})", str(exc)[:100])

    def test_responsive_layouts(self, page: Page, base_url: str) -> None:
        print("\n📱 Responsive Layout Tests")
        viewports: list[tuple[int, int, str]] = [
            (375, 812, "Mobile (iPhone)"),
            (768, 1024, "Tablet (iPad)"),
            (1280, 800, "Desktop"),
            (1920, 1080, "Full HD"),
        ]

        self.open_page(page, base_url, timeout=30000)
        self.wait_for_flutter(page)

        for width, height, name in viewports:
            try:
                page.set_viewport_size({"width": width, "height": height})
                time.sleep(1)
                body_width = page.evaluate("() => document.body.scrollWidth")
                if body_width > 0:
                    self.log_pass(
                        f"{name} ({width}x{height}) - body width: {body_width}px"
                    )
                else:
                    self.log_fail(name, "body width is 0")
            except PlaywrightError as exc:
                self.log_fail(name, str(exc)[:100])

    def test_assets_and_rendering(self, page: Page, base_url: str) -> None:
        print("\n🖼️  Asset & Rendering Tests")
        self.open_page(page, base_url, timeout=30000)
        try:
            page.wait_for_function(
                """
                () => document.querySelector('flt-glass-pane') !== null ||
                      document.querySelector('flt-renderer') !== null
                """,
                timeout=30000,
            )
            time.sleep(1)
        except PlaywrightError as exc:
            self.log_warn("Flutter renderer wait", str(exc)[:100])

        try:
            wasm_config = page.evaluate(
                """
                () => {
                    if (window._flutter && window._flutter.buildConfig) {
                        const builds = window._flutter.buildConfig.builds || [];
                        return builds.some(b => b.compileTarget === 'dart2wasm');
                    }
                    return false;
                }
                """
            )
            if wasm_config:
                self.log_pass("WASM build configured")
            else:
                self.log_warn("WASM build", "No dart2wasm build found in config")
        except PlaywrightError as exc:
            self.log_fail("WASM check", str(exc)[:100])

        try:
            has_glass_pane = page.evaluate("() => document.querySelector('flt-glass-pane') !== null")
            if has_glass_pane:
                self.log_pass("Flutter glass pane rendered")
            else:
                self.log_fail("Flutter glass pane", "Element not found")
        except PlaywrightError as exc:
            self.log_fail("Flutter glass pane", str(exc)[:100])

        try:
            has_canvas = page.evaluate("() => document.querySelector('canvas') !== null")
            if has_canvas:
                self.log_pass("Canvas element present")
            else:
                has_dom_renderer = page.evaluate("() => document.querySelector('flt-glass-pane') !== null")
                if has_dom_renderer:
                    self.log_pass("Flutter renderer present (DOM-based)")
                else:
                    self.log_fail("Canvas/renderer", "Neither canvas nor Flutter renderer found")
        except PlaywrightError as exc:
            self.log_fail("Canvas check", str(exc)[:100])

        try:
            failed_resources = page.evaluate(
                """
                () => {
                    const entries = performance.getEntriesByType('resource');
                    return entries.filter(e => e.responseStatus >= 400).map(e => ({url: e.name, status: e.responseStatus}));
                }
                """
            )
            if len(failed_resources) == 0:
                self.log_pass("No failed resource loads")
            else:
                unexpected = [resource for resource in failed_resources if 'blog' not in resource['url'].lower()]
                if unexpected:
                    self.log_warn("Failed resources", f"{len(unexpected)} unexpected 4xx/5xx responses")
                else:
                    self.log_pass("No unexpected failed resource loads")
        except PlaywrightError as exc:
            self.log_fail("Resource check", str(exc)[:100])

    def test_performance(self, page: Page, base_url: str) -> None:
        print("\n⚡ Performance Metrics")
        self.open_page(page, base_url, timeout=30000)
        self.wait_for_flutter(page)

        try:
            perf_metrics = page.evaluate(
                """
                () => {
                    const nav = performance.getEntriesByType('navigation')[0];
                    const resources = performance.getEntriesByType('resource');
                    const wasm = resources.find(r => r.name.includes('.wasm'));
                    return {
                        domContentLoaded: nav.domContentLoadedEventEnd - nav.startTime,
                        loadComplete: nav.loadEventEnd - nav.startTime,
                        totalResources: resources.length,
                        wasmLoadTime: wasm ? wasm.duration : null,
                        wasmSize: wasm ? wasm.transferSize : null,
                    };
                }
                """
            )
            dom_ready = perf_metrics.get("domContentLoaded", 0)
            load_complete = perf_metrics.get("loadComplete", 0)
            total_resources = perf_metrics.get("totalResources", 0)
            wasm_time = perf_metrics.get("wasmLoadTime")
            wasm_size = perf_metrics.get("wasmSize")

            self.log_pass(f"DOM content loaded: {dom_ready:.0f}ms")
            self.log_pass(f"Page load complete: {load_complete:.0f}ms")
            self.log_pass(f"Total resources loaded: {total_resources}")

            if wasm_time is not None:
                self.log_pass(f"WASM load time: {wasm_time:.0f}ms")
                if wasm_size:
                    self.log_pass(f"WASM size: {wasm_size / 1024:.0f}KB")
                else:
                    self.log_warn("WASM size", "transferSize not available")
            else:
                self.log_warn("WASM load time", "WASM resource not found in performance entries")

            if load_complete > 5000:
                self.log_warn("Slow load", f"Page took {load_complete:.0f}ms to load (>5s)")
        except PlaywrightError as exc:
            self.log_fail("Performance metrics", str(exc)[:100])

    def test_ui_interactions(self, page: Page, base_url: str) -> None:
        print("\n🎨 UI Interaction Tests")
        self.open_page(page, base_url, timeout=30000)

        try:
            page.wait_for_function(
                """
                () => document.querySelector('flt-glass-pane') !== null ||
                      document.querySelector('flt-renderer') !== null
                """,
                timeout=30000,
            )
            time.sleep(1)

            loading_visible = page.evaluate(
                """
                () => {
                    const loader = document.querySelector('.loading');
                    return loader && !loader.classList.contains('fade-out');
                }
                """
            )
            if not loading_visible:
                self.log_pass("Loading screen faded out")
            else:
                self.log_warn("Loading screen", "Still visible after Flutter rendered")
        except PlaywrightError as exc:
            self.log_fail("Loading screen check", str(exc)[:100])

        try:
            cookie_notice = page.evaluate("() => document.getElementById('cookie-notice') !== null")
            if cookie_notice:
                self.log_pass("Cookie notice present")
            else:
                self.log_warn("Cookie notice", "Element not found")
        except PlaywrightError as exc:
            self.log_fail("Cookie notice", str(exc)[:100])

        try:
            cookie_btn = page.locator("#cookie-consent")
            if cookie_btn.is_visible():
                cookie_btn.click()
                time.sleep(1)
                cookie_hidden = page.evaluate(
                    """
                    () => {
                        const notice = document.getElementById('cookie-notice');
                        return notice && getComputedStyle(notice).display === 'none';
                    }
                    """
                )
                if cookie_hidden:
                    self.log_pass("Cookie consent button dismisses notice")
                else:
                    self.log_warn("Cookie consent", "Notice not hidden after click (may use different mechanism)")
            else:
                self.log_skip("Cookie consent", "Button not visible")
        except PlaywrightError as exc:
            self.log_fail("Cookie consent", str(exc)[:100])

        try:
            has_nav = page.evaluate(
                """
                () => {
                    const glassPane = document.querySelector('flt-glass-pane');
                    return glassPane ? 'flutter-rendered' : 'missing';
                }
                """
            )
            if has_nav == "flutter-rendered":
                self.log_pass("Navigation rendered (Flutter glass pane)")
            else:
                self.log_warn("Navigation", "No Flutter renderer found")
        except PlaywrightError as exc:
            self.log_fail("Navigation bar", str(exc)[:100])

        try:
            prefers_dark = page.evaluate(
                """
                () => window.matchMedia('(prefers-color-scheme: dark)').matches
                """
            )
            self.log_pass(f"Color scheme preference detected: {'dark' if prefers_dark else 'light'}")
        except PlaywrightError as exc:
            self.log_fail("Dark mode check", str(exc)[:100])

    def report_console_logs(self) -> bool:
        print("\n📋 Console Log Summary")

        seen = set()
        unique_logs = []
        for log in self.console_logs:
            key = (log["type"], log["text"][:100])
            if key not in seen:
                seen.add(key)
                unique_logs.append(log)

        has_errors = False
        for log in unique_logs:
            log_type = log["type"]
            text = log["text"]
            if log_type == "error":
                if "404" in text:
                    print(f"  ℹ️  [{log_type}] {text[:200]} (expected - missing private content)")
                elif any(expected in text for expected in self.expected_errors):
                    print(f"  ℹ️  [{log_type}] {text[:200]} (expected - named by the caller)")
                else:
                    print(f"  ❌ [{log_type}] {text[:200]}")
                    has_errors = True
            elif log_type == "warning":
                if "GPU stall" in text or "webglversion" in text.lower():
                    print(f"  ℹ️  [{log_type}] {text[:200]} (expected - headless mode)")
                else:
                    print(f"  ⚠️  [{log_type}] {text[:200]}")
            else:
                print(f"  ℹ️  [{log_type}] {text[:150]}")

        if self.page_errors:
            print("\n  Page Errors:")
            for err in self.page_errors:
                print(f"  ❌ {err[:200]}")
                has_errors = True

        if not has_errors and not unique_logs:
            print("  ✅ No console errors detected!")
        elif not has_errors:
            print("  ✅ No console errors (only expected warnings)")

        return has_errors

    def run_all(self) -> int:
        print("=" * 60)
        print("Flutter Web App - Comprehensive E2E Test Suite")
        print("=" * 60)

        # An SPA server: a route like /aboutMe must get the app, not http.server's 404 page.
        server = http.server.ThreadingHTTPServer(
            ("127.0.0.1", self.port), functools.partial(SpaHandler, directory=str(self.build_dir))
        )
        threading.Thread(target=server.serve_forever, daemon=True).start()

        with sync_playwright() as playwright:
            try:
                print(f"\nLaunching {self.engine} headless...")
                launcher = getattr(playwright, self.engine)
                if self.engine == "chromium":
                    browser = launcher.launch(
                        executable_path=self.chromium_bin,
                        headless=True,
                        args=["--no-sandbox", "--disable-gpu", "--disable-dev-shm-usage"],
                    )
                else:
                    # Firefox is Playwright's own build, installed beside the image's.
                    browser = launcher.launch(headless=True)

                page = browser.new_page()
                self.setup_page(page)

                base_url = f"http://localhost:{self.port}"

                self.test_navigation(page, base_url)
                self.test_responsive_layouts(page, base_url)
                self.test_assets_and_rendering(page, base_url)
                self.test_performance(page, base_url)
                self.test_ui_interactions(page, base_url)

                page.screenshot(path=self.screenshot_path)
                print(f"\n📸 Screenshot saved to: {self.screenshot_path}")

                browser.close()
            except PlaywrightError as exc:
                self.log_fail("Browser run", str(exc)[:100])
            finally:
                server.shutdown()
                server.server_close()
                print("\nServer stopped.")

        has_console_issues = self.report_console_logs()
        self.report_network()

        print("\n" + "=" * 60)
        print("TEST SUMMARY")
        print("=" * 60)
        print(f"  ✅ Passed:   {self.results['passed']}")
        print(f"  ❌ Failed:   {self.results['failed']}")
        print(f"  ⚠️  Warnings: {self.results['warnings']}")
        print(f"  ⏭️  Skipped:  {self.results['skipped']}")

        if self.failures:
            print("\n  Failed tests:")
            for failure in self.failures:
                print(f"    - {failure}")

        overall_pass = self.results["failed"] == 0 and not has_console_issues
        if overall_pass:
            print("\n🎉 All tests passed!")
        else:
            print("\n⚠️  Some tests failed or had errors")

        return 0 if overall_pass else 1


if __name__ == "__main__":
    arguments = parse_args()
    build_dir = Path(arguments.build_dir).resolve()
    if not build_dir.is_dir():
        print(f"Build directory not found: {build_dir}")
        sys.exit(1)

    suite = E2ETestSuite(
        build_dir=build_dir,
        port=arguments.port,
        chromium_bin=arguments.chromium_bin,
        engine=arguments.engine,
        screenshot_path=arguments.screenshot_path,
        routes=arguments.routes,
        forbidden_hosts=arguments.forbidden_hosts,
        expected_errors=arguments.expected_errors,
    )
    sys.exit(suite.run_all())
