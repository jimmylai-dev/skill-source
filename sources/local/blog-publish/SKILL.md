---
name: blog-publish
description: 把 Obsidian 寫好的文章發到 Hugo 部落格（jimmylai-dev.github.io），再發 LinkedIn 版。Use when 要發新文章、更新已上線的文章，或發部落格文章的 LinkedIn 版。
---

# 部落格與 LinkedIn 發文

流程只寫在 Obsidian 的 `Projects/blog/部落格發文流程.md`，這個 skill 不另外寫一份。

1. 用 `obsidian-vault` skill 的 `vault-path.sh` 找到 vault。找到 vault 但沒有這份筆記，而 stderr 列出「其他 vault」時，先問使用者是不是選錯 vault。其他找不到 vault 或筆記的情況，告訴使用者這台電腦沒有發文流程，停下。
2. 完整讀 `部落格發文流程.md`，照它的步驟做，從使用者要的那一步開始（例如只改文章就從第 3 步開始）。
3. 改到筆記裡的文字時，照 `obsidian-vault` skill 的寫入規則，包括第 4 步的潤稿。

安全規則（流程筆記也有寫，這裡重複是因為發出去就收不回）：

- 發 LinkedIn 之前，先讓使用者看過最終文字和配圖，得到同意才發。
- 部落格和 LinkedIn 都是公開的：不寫公司內部網址、系統代號、合作銀行名稱、單號和數據。
- 部落格 repo 的 commit 不加 `Co-Authored-By`、`Claude-Session`。
