# claude-zotero-connect

一个 Claude Code skill，在本地搭建 Zotero 7 + 两个 MCP 服务器，让你在终端里就能按语义搜索论文、管理文献库。

两个服务器各管各的：zotero-mcp 负责结构化查询（作者、年份、标签、DOI）和文献管理（添加论文、整理收藏夹、标注 PDF）。knowledge-rag 负责全文语义检索，用 ChromaDB 向量库在所有 PDF 里找内容。单独用哪个都有短板，合在一起刚好互补。

全部本地运行，不依赖外部 API，除了 Zotero 自带的同步功能外不需要额外订阅。

## 搭完之后能干什么

- 按作者、年份、标签、DOI、收藏夹搜论文
- 用自然语言提问，比如"GaN HEMT 击穿电压相关的论文"，按语义相似度排序返回结果
- 浏览器 Connector 保存的、WebDAV 同步来的、手动导入的新 PDF，几秒内自动进入索引
- 通过 DOI 或 URL 添加论文，整理收藏夹，标注 PDF，导出引用格式
- systemd 服务保证 Zotero 和索引器重启后自动恢复；定时器每 30 分钟兜底重新索引

## 架构

```
                    Claude Code
                   /           \
          zotero-mcp          knowledge-rag
       (元数据 + 管理)        (全文语义检索)
              |                     |
         Zotero 7 API         ChromaDB 向量库
              |                     |
         ~/Zotero/storage/ ──bind mount──> ~/knowledge-rag/documents/zotero-papers/
              |
         WebDAV / Zotero 同步
```

什么时候用哪个：

| 你想要... | 用 | 原因 |
|-----------|-----|------|
| 找某个作者的论文 | zotero-mcp `search_items` | 结构化元数据查询 |
| 找某个主题的论文 | zotero-mcp `semantic_search` | 搜摘要和标题 |
| 找哪篇论文提到了某个细节 | knowledge-rag `search_knowledge` | 全文检索所有 PDF |
| 搜手册或课程笔记 | knowledge-rag `search_knowledge` | 覆盖非 Zotero 文档 |

## 系统要求

- 带 systemd 的 Linux（在 RHEL 9 上测试过，Fedora、Ubuntu、Arch 应该都行）
- Python 3.10+
- 约 4 GB 空闲内存（嵌入模型 + ChromaDB + Zotero 合计）
- sudo 权限（装 Zotero 和设置 bind mount 需要）
- Zotero 账号（可选，用于云同步）

## 安装

### 作为 Claude Code skill 安装

```bash
claude skill add --global starlight-w/claude-zotero-connect
```

然后跟 Claude Code 说：

> "帮我搭建文献管理系统"

它会分 7 个阶段交互式引导你完成，根据你的系统情况调整。

### 手动参考

`references/` 目录里有每个阶段的独立指南：

1. `phase1-zotero.md` — Zotero 7 安装和首次启动配置
2. `phase2-knowledge-rag.md` — knowledge-rag 部署，嵌入模型选择
3. `phase3-zotero-mcp.md` — zotero-mcp 安装，语义索引构建
4. `phase4-wiring.md` — Bind mount（为什么 symlink 配合 inotify 不行）
5. `phase5-automation.md` — systemd 服务、定时器、OOM 防护
6. `phase6-claude-config.md` — `~/.claude.json` 的 MCP 配置

## 用法

```
# 找一篇你只记得大概内容的论文
> zotero_semantic_search("breakdown voltage in GaN power devices")

# 读全文
> zotero_get_item_fulltext(item_key="ABCD1234")

# 在所有 PDF 里搜一个具体细节
> search_knowledge("trap-assisted tunneling model parameters")

# 用 DOI 添加新论文
> zotero_add_by_doi(doi="10.1109/TED.2023.1234567")

# 整理文献库
> zotero_create_collection(name="博士第三章")
> zotero_update_item(item_key="KEY", add_tags=["重要", "待读"])
```

## 健康检查

自带一个诊断脚本，一次检查 13 个组件：

```bash
bash ~/.claude/skills/claude-zotero-connect/scripts/health-check.sh
```

输出长这样：
```
=== Literature System Health Check ===

[PASS] Zotero binary exists
[PASS] Zotero service running
[PASS] Zotero API responding
[PASS] Bind mount active (705 items visible)
[PASS] Bind mount in fstab (survives reboot)
[PASS] knowledge-rag installed
[PASS] Embedding model cached
[PASS] zotero-mcp installed
[PASS] Maintenance timer active (next: 2026-05-21 14:30)
[PASS] User linger enabled
[PASS] Available memory: 6234MB
[PASS] No OOM kills in dmesg
[PASS] Exclude pattern configured (zotero-papers)

=== Done ===
```

## 为什么这么设计

这套系统在 RHEL 9 上跑了几个月，管着 700 多篇论文。有些决定不是一眼能看出道理的：

**Bind mount 而不是 symlink。** inotify 跟不了跨文件系统边界的 symlink。用 symlink 的话，文件监控永远看不到新 PDF。`mount --bind` 让同一个目录出现在两个路径上，inotify 在两边都能正常工作。

**两个 MCP 而不是一个。** zotero-mcp 擅长结构化查询和文献管理，但不做全文检索。knowledge-rag 擅长语义检索文档内容，但对 Zotero 元数据一无所知。合起来用，各做各擅长的事。

**Watchdog + 定时器双保险。** Watchdog 实时检测新文件（5 秒防抖）。30 分钟的 systemd 定时器兜底：批量同步、服务重启间隙、inotify 队列溢出这些边界情况，定时器能补上。

**OOM 防护。** 嵌入模型的内存占用不可预测。不加限制的话，一次索引就能把 Zotero 和 ChromaDB 一起拖垮。系统用了五层防护：维护服务 `MemoryMax=4G`、Zotero 设 `OOMScoreAdjust=-100`（内核优先杀别的）、`RestartPreventExitStatus=SIGKILL`（OOM 后不反复重启）、oneshot 执行（不并发索引）、`Nice=10`。

**清除代理变量。** 高校和企业网络常有 HTTP 代理。MCP 服务器连 localhost 时如果走了代理就会失败。所有代理变量在 service 文件和 MCP 环境配置里都显式清空。

**排除模式。** knowledge-rag 配置里不加 `exclude_patterns: ["zotero-papers"]` 的话，定时器会重复索引 zotero-mcp 已经处理过的 PDF。

## 脚本

| 脚本 | 用途 |
|------|------|
| `scripts/health-check.sh` | 检查 13 个系统组件，报告 PASS/FAIL/WARN |
| `scripts/generate-configs.sh` | 给指定用户名一键生成所有配置文件 |

## 故障排查

| 现象 | 可能原因 | 修复 |
|------|---------|------|
| MCP 随机断连 | OOM killer | 给维护服务加 `MemoryMax=4G` |
| knowledge-rag 看不到新 PDF | 用了 symlink 而不是 bind mount | 换成 `mount --bind` |
| 定时器跑了但没效果 | 代理环境变量泄漏到 service | 在 service Environment 里清除所有代理变量 |
| Zotero headless 启动失败 | 没设 DISPLAY 变量 | 用 `xvfb-run -a` 兜底 |
| 嵌入模型下载失败 | 代理拦截了下载 | 设 `FASTEMBED_CACHE_PATH`，清除代理变量 |
| "Collection not found" 报错 | ChromaDB 并发访问 | 杀掉残留进程，加 MemoryMax |

## 测试环境

- RHEL 9 (x86_64)，16 GB 内存，700+ 篇论文
- Python 3.11, Zotero 7.0.x, knowledge-rag 0.3.x, zotero-mcp-server 0.8.x

## 致谢

- [Zotero](https://www.zotero.org/) — 开源文献管理器
- [zotero-mcp](https://github.com/54yyyu/zotero-mcp) by 54yyyu — Zotero MCP 服务器
- [knowledge-rag](https://github.com/AkshayKumarC132/knowledge-rag) — 本地语义检索 MCP 服务器
- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) — Anthropic 的 CLI 工具

## 许可证

MIT
