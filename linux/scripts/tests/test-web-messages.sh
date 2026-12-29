#!/usr/bin/env bash
# The start screen's and the cookie notice's messages in node, against a fake page: German, French and English by the browser's language, and a page that lacks one of them. See shared/web/README.md
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
WEB="${TESTS_DIR}/../../../shared/web/javascript"
t_private_tmpdir
w="$(t_mktemp -d)"

t_skip_unless "node" node --version

cat > "${w}/messages.mjs" <<'EOF_JS'
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
const [folder, language, ...ids] = process.argv.slice(2);
const page = Object.fromEntries(ids.map((id) => [id, { textContent: '' }]));
const document = { readyState: 'complete', getElementById: (id) => page[id] ?? null };
const context = vm.createContext({ document, navigator: { language } });
for (const file of ['utils.js', 'init.js']) vm.runInContext(readFileSync(`${folder}/${file}`, 'utf8'), context);
for (const id of ids) console.log(`${id}: ${page[id].textContent.split('\n')[0]}`);
EOF_JS

says() { node "${w}/messages.mjs" "${WEB}" "$@"; }

german="message: Ich verwende ausschließlich technisch notwendige Cookies, um Dienstleistungen zu erbringen.
loading-message: Noch etwas Geduld …"
french="message: Je n'utilise que les cookies techniquement nécessaires au fonctionnement de ce service.
loading-message: Encore un peu de patience …"
english="message: I only use technically necessary cookies to provide services.
loading-message: You will be there soon …"

t_case "the messages follow the browser's language"
for language in de de-AT; do
  t_assert_eq "${german}" "$(says "${language}" message loading-message)" "${language} is German"
done
for language in fr fr-CA; do
  t_assert_eq "${french}" "$(says "${language}" message loading-message)" "${language} is French"
done
for language in en-GB it; do
  t_assert_eq "${english}" "$(says "${language}" message loading-message)" "${language} is English"
done

t_case "a page without the notice still says it loads"
t_assert_eq "loading-message: Encore un peu de patience …" "$(says fr loading-message)"

t_summary
