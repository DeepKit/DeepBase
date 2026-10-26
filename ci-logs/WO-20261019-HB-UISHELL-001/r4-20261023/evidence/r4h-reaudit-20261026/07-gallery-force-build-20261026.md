# 旧/新 Gallery 强建复跑（2026-10-26，当前 HEAD `3a6f046`）

WO-20261019-HB-UISHELL-001 §17.3 H 项 —「新旧 Gallery 强建」。本文件 0 个 Markdown 链接。

## 结论

**两者均在当前 HEAD 强建成功，exit 0、编译 error=0、产物 PE Machine `0x8664`。**

| 入口 | 源 | 编译 | 行数 | 产物 | 尺寸 | PE | SHA-256 |
|---|---|---|---|---|---|---|---|
| 新 Gallery | `Tools\UIShellGallery\HB.UIShellGallery.dpr` | exit 0，0 error，3.2s | 27,553 | `HB.UIShellGallery.exe` | 6,253,056 | `0x8664` | `07331DF34576405FA327C4B9E99EB40E76D6F92B9BD73AF7AA25D832649263B3` |
| 旧 Gallery | `Tools\Gallery\hbtheme_gallery.dpr` | exit 0，0 error，2.1s | 15,525 | `hbtheme_gallery.exe` | 4,984,320 | `0x8664` | `D40F3E751144DF8DBA320311AE89B1A1A0E30DE4BB343355ACA646B0C2268FE2` |

## 命令（可复跑）

沿用 `evidence\r4e-gallery-build\` 中 `new_gallery_build.cmd` / `old_gallery_build.cmd` 的配方，
仅把 `-E` 输出目录改到仓库外 scratch，以免写入已归档证据树：

```
call <studio>\bin\rsvars.bat && <studio>\bin64\dcc64.exe -B -Q \
  -U"Core;VCL;Persistence;DeepAxis;Features;include;<scratch>\dcu;<repo>\TestResults\dcp64" \
  -I"include;VCL" -R"include;VCL" -N0"<scratch>\dcu" -E"<scratch>\out" <dpr>
```

- 编译器 `…\Studio\37.0\bin64\dcc64.exe`，SHA-256 `BCCB18E940BFFECB9B1AE905F9F04E481A7A4EB37A1B6756C3D736A3EEDD8E39`，banner `version 37.0`
- `-B` 为强制全建，不复用任何中间态
- 判定纪律：不看退出码结案，同时满足 banner=37.0、error_count=0、产物落盘且尺寸非平凡、PE=`0x8664`

## 与 2026-10-23 旧证的差别

`evidence\r4e-gallery-build\` 中 `old_gallery_build.log`（774 B）/ `new_gallery_build.log`（1,160 B）
与两个 `.exit`（均为 `0`）为 2026-10-23 记录，原样保留不改。
本文件是当前 HEAD 的复跑记录；两者结论一致（均 exit 0、强建成功），
但产物字节数不同（源码自 2026-10-23 起被 R4-D2/D3/D3A/D4/D5 系列提交改动），
**不构成分歧**。

## 归属说明

两个 Gallery 都是**消费方**（gallery 是被验对象，不是被改对象），本轮零源码修改。
