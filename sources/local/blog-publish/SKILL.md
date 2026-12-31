---
name: blog-publish
description: 把 Obsidian 寫好的文章發到 Hugo 部落格（jimmylai-dev.github.io），再發 LinkedIn 版。Use when 要發新文章、更新已上線的文章，或發部落格文章的 LinkedIn 版。部落格文章的 LinkedIn 版一律從這裡開始，`linkedin-repurposer` 只在使用者點名，或流程筆記要用到時才用。
---

# 部落格與 LinkedIn 發文

流程只寫在 Obsidian 的 `Projects/blog/部落格發文流程.md`，這個 skill 不另外寫一份。

1. 用 `obsidian-vault` skill 的 `vault-path.sh` 找到 vault。找到 vault 但沒有這份筆記，而 stderr 列出「其他 vault」時，先問使用者是不是選錯 vault。其他找不到 vault 或筆記的情況，告訴使用者這台電腦沒有發文流程，停下。
2. 完整讀 `部落格發文流程.md`，照它的步驟做，從使用者要的那一步開始。
3. 改到筆記裡的文字時，照 `obsidian-vault` skill 的寫入規則，包括潤稿。例外：`draft-review` 審稿後的小修改不用再潤，免得文字跟審過的版本不同。

安全規則（流程筆記也有寫，這裡重複是因為發出去就收不回）：

- 部落格文章上線或更新：使用者說「發」或「更新上去」就算同意。但如果有使用者還沒看過的文字或圖片改動，先給使用者看過再 push。
- 發布、修改或刪除 LinkedIn 貼文之前，先讓使用者看過最終文字和配圖，得到同意才做。
- 部落格和 LinkedIn 都是公開的：不寫公司內部網址、系統代號、合作銀行名稱、單號和數據。
- 部落格 repo 的 commit 不加 `Co-Authored-By`、`Claude-Session`。
