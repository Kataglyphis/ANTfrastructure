"""Hand-counted fixtures for the report-only Rust, Dart, C/C++, JavaScript, CMake and Python unit readers in lang_units.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import lang_units

RUST = """use std::fmt;
/// doc with { brace
pub struct S<'a> {
    x: &'a str,
}
impl<'a> S<'a> {
    pub fn new(x: &'a str) -> Self {
        let c = '{';
        let r = r#"}"#;
        /* outer /* inner */ } */
        Self { x }
    }
}
#[test]
fn t() -> Result<(), String> {
    let f = |x: u8| { x + 1 };
    Ok(())
}
"""
DART = '''class A extends B {
  int get size {
    return 1;
  }
  @override
  Widget build(BuildContext c) {
    final s = "x ${c.map((e) { return "}"; })} y";
    final t = r'}';
    final u = """
}""";
    return s;
  }
  A({required this.x}) : super() {
  }
}
void main() {
}
'''
CPP = """#include <x>
#define M(a) do { a; } while (0)
namespace ns {
template <typename T = int>
static int add(int a, int b = 3) noexcept {
  const char* s = "}{";  // }
  char c = '{';
  auto r = R"x({{)x";
  if (a) { return 1; }
  return a + b;
}
class Foo : public Bar {
 public:
  Foo() : a_{1}, b_(2) {
    x();
  }
  ~Foo() override {}
  bool operator==(const Foo& o) const { return true; }
  int v = 1'000'000;
};
}  // namespace ns
extern "C" int c_api(void) {
  /* { */
  return 0;
}
auto lam = [](int x) { return x; };
"""
CPP_COLONS = """inline auto path(const std::filesystem::path& dir) -> std::optional<std::filesystem::path>
{
  return dir;
}
struct Baz : Base {
 public:
  int size() const {
    return 1;
  }
  Baz(std::string s) : name_(std::move(s)), id_{ns::next()} {
    run();
  }
  auto kind() -> ns::Kind {
    return ns::Kind::a;
  }
};
int after(int x) {
  return x;
}
"""
JAVASCRIPT = """const brace = /[/{]+\\/{/g;
const half = total / 2; const rest = "{" / 2;
export async function load(url) {
  // } in a comment
  return `
{ ${url.replace(/}/g, `}${"}"}`)} }`;
}
const pick = async (a, b) => {
  return a;
};
let one = x => {
  return x;
}
class Panel {
  #open = false;
  render(node) {
    if (node) { return "}"; }
  }
}
module.exports = { run: function (a) {
  return a;
} };
"""
CMAKE = """#[=[ function(gone) ]] is still a comment
]=]
set(TEXT [==[ endfunction() ]] ]==])
function(add_rows name) # endfunction()
  message("a \\" quoted endfunction() ${name}")
  string(REPLACE \\" x out "${name}")
endfunction()
"""
PYTHON = '''import os


@decorator
def first(a):
    """Doc."""
    return a  # trailing


class K:
    def method(self):
        def inner():
            return 1
        return inner

    value = 3
x = f"{os.sep}"
'''


class BraceLanguages(unittest.TestCase):
    """(name, first line, line count) per outermost function, counted by hand."""

    def test_rust(self) -> None:
        self.assertEqual([("new", 7, 6), ("t", 15, 4)], lang_units.functions(RUST, "rust"))

    def test_dart(self) -> None:
        self.assertEqual([("size", 2, 3), ("build", 6, 7), ("A", 13, 2), ("main", 16, 2)],
                         lang_units.functions(DART, "dart"))

    def test_cpp(self) -> None:
        self.assertEqual([("add", 5, 7), ("Foo", 14, 3), ("~Foo", 17, 1), ("operator==", 18, 1),
                          ("c_api", 22, 4)], lang_units.functions(CPP, "c-cpp"))

    def test_cpp_colons(self) -> None:
        self.assertEqual([("path", 1, 4), ("size", 7, 3), ("Baz", 10, 3), ("kind", 13, 3),
                          ("after", 17, 3)], lang_units.functions(CPP_COLONS, "c-cpp"))

    def test_javascript(self) -> None:
        self.assertEqual([("load", 3, 5), ("pick", 8, 3), ("one", 11, 3), ("render", 16, 3), ("run", 20, 3)],
                         lang_units.functions(JAVASCRIPT, "javascript"))

    def test_a_javascript_slash_after_a_value_divides(self) -> None:
        masked = lang_units.mask(JAVASCRIPT, "javascript").split("\n")
        self.assertEqual("const half = total / 2; const rest =     / 2;", masked[1])

    def test_cmake_brackets_and_escapes(self) -> None:
        masked = lang_units.mask(CMAKE, "cmake").split("\n")
        self.assertEqual(["", "", "set(TEXT )", "function(add_rows name)", "message( )", "string(REPLACE x out )",
                          "endfunction()", ""], [" ".join(line.split()) for line in masked])

    def test_mask_keeps_lines(self) -> None:
        for text, lang in ((RUST, "rust"), (DART, "dart"), (CPP, "c-cpp"), (JAVASCRIPT, "javascript"), (CMAKE, "cmake")):
            for quotes in (False, True):
                masked = lang_units.mask(text, lang, quotes=quotes)
                self.assertEqual(len(text), len(masked))
                self.assertEqual(text.count("\n"), masked.count("\n"))

    def test_strings_masked_keeps_comments(self) -> None:
        rust = 'let r = r#"in raw"#; // kept\n/* block kept */ let s = "in plain";\n'
        lines = lang_units.strings_masked(rust, "rust")
        self.assertEqual(3, len(lines))
        self.assertEqual(["let r =", "; // kept", "/* block kept */ let s =", ";"],
                         [part.strip() for line in lines[:2] for part in line.split("  ") if part.strip()])
        self.assertEqual(['x = ""' + " " * 6 + "# kept", ""],lang_units.strings_masked('x = "gone"  # kept\n', "python"))


class DuplicateUnits(unittest.TestCase):
    """What the weekly reuse report compares: a literal stays one token, a comment cuts no block."""

    def test_quotes_keep_a_literal_as_one_token(self) -> None:
        self.assertEqual('x = ""  + "" ; ' + " " * 7, lang_units.mask('x = "a" + "b"; // "c" ', "javascript", quotes=True))

    def test_chunks_cut_at_blank_lines_and_not_at_comments(self) -> None:
        raw = ["a;", "// why", "b;", "", "f() {", "}", "c;"]
        masked = ["a;", "", "b;", "", "f() {", "}", "c;"]
        self.assertEqual([(1, "a;\n\nb;"), (5, "f() {\n}"), (7, "c;")], lang_units.chunks(masked, {5: 6}, raw))


class TestBodies(unittest.TestCase):
    def test_only_a_dart_test_files_main_is_a_test_body(self) -> None:
        self.assertTrue(lang_units.is_test_body("test/widget_test.dart", "dart", "main"))
        self.assertTrue(lang_units.is_test_body("integration_test/app_test.dart", "dart", "main"))
        self.assertFalse(lang_units.is_test_body("lib/main.dart", "dart", "main"), "product main")
        self.assertFalse(lang_units.is_test_body("test/widget_test.dart", "dart", "helper"))
        self.assertFalse(lang_units.is_test_body("tests/it_test.rs", "rust", "main"))


class PythonUnits(unittest.TestCase):
    def test_units_and_masking(self) -> None:
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "sample.py"
            path.write_text(PYTHON, encoding="utf-8")
            units = lang_units.py_units(path)
            (path.parent / "broken.py").write_text("def broken(:\n", encoding="utf-8")
            broken = lang_units.py_units(path.parent / "broken.py")
        self.assertEqual([1, 4, 10, 11, 16], [start for start, _text in units])
        text = dict(units)
        self.assertNotIn("Doc", text[4])
        self.assertNotIn("trailing", text[4])
        self.assertIn("def inner", text[11])
        self.assertNotIn("os.sep", text[16])
        self.assertEqual([], broken)


if __name__ == "__main__":
    unittest.main()
