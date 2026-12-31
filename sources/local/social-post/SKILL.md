---
name: social-post
description: 把一件小事或想法寫成 X、Threads、LinkedIn 個人貼文，審稿、用 Chrome 發布並記錄。Use when 要寫、審、發布、修改或刪除個人社群貼文。個人貼文一律從這裡開始，`x-post-writer`、`threads-post-writer`、`linkedin-post-writer` 只在使用者點名，或流程筆記要用到時才用。從部落格文章濃縮的 LinkedIn 版用 blog-publish。
---

# 社群發文

流程只寫在 Obsidian 的 `Projects/blog/社群發文流程.md`，這個 skill 不另外寫一份。

1. 用 `obsidian-vault` skill 的 `vault-path.sh` 找到 vault。找到 vault 但沒有這份筆記，而 stderr 列出「其他 vault」時，先問使用者是不是選錯 vault。其他找不到 vault 或筆記的情況，告訴使用者這台電腦沒有社群發文流程，停下。
2. 完整讀 `社群發文流程.md`，從使用者要的那一步開始。
3. 使用者對流程有新的意見時，改那份筆記；對語氣的意見，改該平台的 `voice-profile.md`（使用者填好的那份，不是 skill 附的範本）。

安全規則（發出去就收不回，所以這裡重複）：

- 發布、修改或刪除之前，先讓使用者看過最終文字、圖片和帳號，得到同意才做。
- 經歷、感受和觀點只寫使用者說過的，不知道就問。
- 不提 podcast，不寫公司內部資訊，例如內部網址、系統代號、合作銀行名稱、單號和數據。
