
# [LiteRTLM-winfix sentencepiece-spm-tools] the spm CLI tools cannot link (abseil flags, protobuf), and nothing runs them.
include("${CMAKE_CURRENT_LIST_DIR}/patch-assert.cmake")
file(READ "${SENTENCE_SRC_DIR}/src/CMakeLists.txt" _sp_src)
patch_replace_required(_sp_src "add_executable(spm_encode spm_encode_main.cc)" "if(FALSE) # LiteRTLM-winfix: skip unused spm CLI tools (abseil-flags/protobuf link failure)\nadd_executable(spm_encode spm_encode_main.cc)" "sentencepiece: open if(FALSE) around the spm CLI tools")
patch_replace_required(_sp_src "list(APPEND SPM_INSTALLTARGETS" "endif() # LiteRTLM-winfix: end skip spm CLI tools\nif(FALSE) # LiteRTLM-winfix: exclude spm tools from install\nlist(APPEND SPM_INSTALLTARGETS" "sentencepiece: close the tools block and open the install-exclude block")
patch_replace_required(_sp_src "  spm_encode spm_decode spm_normalize spm_train spm_export_vocab)" "  spm_encode spm_decode spm_normalize spm_train spm_export_vocab)\nendif() # LiteRTLM-winfix" "sentencepiece: close the install-exclude block")
file(WRITE "${SENTENCE_SRC_DIR}/src/CMakeLists.txt" "${_sp_src}")
message(STATUS "[LiteRTLM] Patched sentencepiece src/CMakeLists.txt: skipped spm CLI tools")
