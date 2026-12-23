# The family menu on API docs sites

The bar at the top that switches between the family's sites comes from DocumANTation's theme
([its page](https://github.com/Kataglyphis/DocumANTation/blob/develop/docs/docs-theme.md#the-family-menu-and-footer)).
Sphinx sites get it from the theme.

## How an API page gets it

For dartdoc and rustdoc, `docs-site.sh build <site>` runs
`linux/scripts/lib/docs-family-menu.py` after the build, so a repository sets nothing:

- It renders the theme's own template, `family.json`, styles and script into `kataglyphis-family/` at
  the site's root, and adds one stylesheet link and one script tag to each generated page. A new site
  or demo in `family.json` changes that folder only, not thousands of pages.
- The current site is the one whose `repo` matches the checkout's `origin`.
- Redirect pages, web apps and pages with the menu stay as they are.

`test-docs-family-menu.sh` holds it. The [sidebar check](docs-sites.md#the-sidebar-toggle-check) runs
after it and proves that the bar covers no toggle.
