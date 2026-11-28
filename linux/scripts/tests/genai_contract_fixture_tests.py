"""genai-contract-fixture.py's fixture and verdicts over a byte-token stand-in for GenAI's tokenizer."""
import importlib.util
import json
import pathlib
import shutil
import sys
import tempfile
import unittest
from types import ModuleType, SimpleNamespace
from typing import Any
from unittest import mock

HELPER = pathlib.Path(sys.argv.pop(1)).resolve()
CASE: dict[str, Any] = {"name": "abc", "model": "tiny-cpu", "messages": [{"role": "user", "content": "abc"}],
                        "max_new_tokens": 4, "must_contain": "de", "expected_ids": [100, 101, 102, 103]}
CONTRACT = {"cases": [CASE, {**CASE, "name": "other model", "model": "else"}]}


def load() -> ModuleType:
    """The helper as a fresh module."""
    spec = importlib.util.spec_from_file_location("genai_contract_fixture", HELPER)
    if spec is None or spec.loader is None:
        raise ImportError(HELPER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class StandInTokenizer:
    """Byte tokens and a chat template that puts a marker before the contents, as a real one adds its role tags."""

    def __init__(self, model: object) -> None:
        self.model = model

    def apply_chat_template(self, messages: str, add_generation_prompt: bool) -> str:
        """The prompt text; the marker only appears with the generation prompt the contract asks for."""
        return (">" if add_generation_prompt else "") + "".join(m["content"] for m in json.loads(messages))

    def encode(self, text: str) -> list[int]:
        """One token per byte."""
        return list(text.encode())

    def decode(self, ids: list[int]) -> str:
        """The bytes back as text."""
        return bytes(ids).decode()


STAND_IN = SimpleNamespace(Model=lambda path: path, Tokenizer=StandInTokenizer)


class ContractFixtureTests(unittest.TestCase):
    """The fixture holds the chat prompt's ids, and a verdict is exact, contains or a failure."""

    def setUp(self) -> None:
        self.helper = load()
        self.work = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.work)
        self.model = self.work / "tiny-cpu"
        self.model.mkdir()
        patcher = mock.patch.object(self.helper.importlib, "import_module", return_value=STAND_IN)
        patcher.start()
        self.addCleanup(patcher.stop)

    def verdict(self, answer: dict[str, Any]) -> str:
        """The one verdict line for the abc case."""
        (line,) = self.helper.verdicts(self.model, CONTRACT, {"generation": [{"name": "abc", **answer}]})
        return line

    def test_the_fixture_has_the_generation_prompt_ids_of_this_models_cases(self) -> None:
        fixture = self.helper.write_fixture(self.model, CONTRACT, self.work / "fixture.json")
        self.assertEqual(list(b">abc"), fixture["prompt_ids"])
        self.assertEqual(["abc"], [c["name"] for c in fixture["cases"]])
        self.assertEqual({"max_new_tokens": 4}, fixture["cases"][0]["options"])

    def test_a_verdict_is_exact_contains_or_a_failure(self) -> None:
        self.assertEqual("exact abc: [100, 101, 102, 103]", self.verdict({"ids": [100, 101, 102, 103]}))
        self.assertTrue(self.verdict({"ids": [100, 101, 120]}).startswith("contains abc"))
        self.assertTrue(self.verdict({"ids": [120, 121]}).startswith("FAIL abc"))
        self.assertTrue(self.verdict({"error": "invalid_options"}).startswith("FAIL abc: no ids (invalid_options)"))

    def test_cases_it_cannot_replay_are_refused(self) -> None:
        for messages in ([{"role": "system", "content": "x"}, {"role": "user", "content": "y"}], [{"role": "assistant", "content": "y"}]):
            with self.assertRaisesRegex(SystemExit, "single user message"):
                self.helper.cases_for({"cases": [{**CASE, "messages": messages}]}, self.model)
        with self.assertRaisesRegex(SystemExit, "no case for tiny-cpu"):
            self.helper.cases_for({"cases": [{**CASE, "model": "else"}]}, self.model)


if __name__ == "__main__":
    unittest.main(verbosity=2)
