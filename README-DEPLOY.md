# 部署说明（pixelfx / 像素风游戏特效集合）

抖音「AIGC前端老陈」视频里那套 244 个像素特效，开源仓库是 **[patch-gg/pixelfx](https://github.com/patch-gg/pixelfx)**（MIT）。
每个特效都是 `src/fx/<分类>/<名字>.js` 里的一小段代码，用 canvas 逐像素画出来，可以塞进任何网页游戏（Phaser / PixiJS / Kaplay / three.js / 原生 canvas），也能导出精灵表给 Godot / Unity / GameMaker / LÖVE 用。

本目录已经克隆、装好依赖、构建完、本地验证通过。要把画廊发布到**你自己的 GitHub**，跑一个脚本就行。

---

## 一、一键部署（推荐）

1. 生成 Token：<https://github.com/settings/tokens>
   - **Classic**：勾 `repo` + `workflow`
   - 或 **Fine-grained**：Repository access 选 All repositories，权限给 `Contents: Read and write`、`Pages: Read and write`、`Workflows: Read and write`、`Administration: Read and write`
2. 在本目录执行：

```powershell
# 方式 A：走 GitHub Actions 构建（源码进 main，长期可维护）
.\deploy.ps1 -Token ghp_你的Token

# 方式 B：不走 Actions，直接把已构建好的 dist/gallery 推到 gh-pages（最快）
.\deploy.ps1 -Token ghp_你的Token -Mode branch

# 指定仓库名 / 组织
.\deploy.ps1 -Token ghp_你的Token -Repo my-pixel-fx -Owner 你的用户名
```

脚本做的事：校验 Token → 建仓库（没有就建）→ 推 main → 开 Pages → 触发构建 → 打印访问地址。
访问地址形如 `https://<你的用户名>.github.io/pixelfx/`，首次生效约 1–2 分钟。

脚本内置 3 次 push 重试和 `http.version=HTTP/1.1`，国内直连 github.com 的 git 传输偶发 RST 时能扛过去。仍然失败就挂代理再跑：

```powershell
$env:HTTPS_PROXY="http://127.0.0.1:7890"; .\deploy.ps1 -Token ghp_你的Token
```

## 二、纯手动（不跑脚本）

```powershell
git remote set-url origin https://github.com/<你>/pixelfx.git
git -c http.version=HTTP/1.1 push -u origin main
```

然后网页操作：仓库 → Settings → Pages → Source 选 **GitHub Actions**（workflow 已在 `.github/workflows/gallery.yml`）。
或者 Source 选 **Deploy from a branch** → 分支 `gh-pages` → `/ (root)`（需先按方式 B 推到 gh-pages）。

## 三、不想用 GitHub 也能立刻上线的两种产物

| 产物 | 说明 | 用法 |
|---|---|---|
| `dist/gallery/` | 纯静态站，5 个文件 1.1 MB，全相对路径，任意子目录可跑 | 丢进任意静态托管（Pages / Netlify / Vercel / Nginx / 对象存储 / 局域网） |
| `dist/page/index.html` | 单页版：字体内联、一个 HTML + 一个 app.js | 只能收「一段页面正文」的宿主也能直接贴 |

本地预览：

```powershell
node static-server.mjs ./dist/gallery 4173
# 打开 http://127.0.0.1:4173/
```

## 四、二次开发

```powershell
npm run gallery              # 源码态热预览（tools/serve.mjs）
node tools/index.mjs         # 扫描 src/fx 重新生成注册表 + docs/CATALOG.md
node tools/build-gallery.mjs # 构建 dist/gallery + dist/page
node tools/render.mjs ice/frost-nova --gif          # 单个特效导出 GIF
node tools/render.mjs fire/torch --gif --opts '{"palette":["#102","#215","#43a","#8cf","#cff","#fff"]}'
node tools/render.mjs ice/frost-nova --sheet        # 导出精灵表 PNG + Aseprite JSON
node tools/sheets.mjs                               # 全库导出精灵表
node tools/new.mjs <分类>/<名字>                     # 新建一个特效骨架
node tools/check.mjs                                # 全库自检
```

在自己项目里调用（零依赖）：

```js
import { createFrame, clearFrame, createFx, composite } from "pixelfx";
import * as frostNova from "pixelfx/fx/ice/frost-nova";

const frame = createFrame(320, 180);
const img = new ImageData(320, 180);
const fx = createFx(frostNova, { x: 160, y: 140 });   // 可传 flip / angle / seed / palette / light

function tick(dt) {
  fx.update(dt);
  clearFrame(frame);
  fx.draw(frame, "back");    // 角色后面
  drawCharacters();
  fx.draw(frame, "front");   // 角色前面
  composite(frame, img.data, "#0b0b12");
  ctx.putImageData(img, 0, 0);   // canvas 用 image-rendering: pixelated 放大
}
```

安装：`npm i github:patch-gg/pixelfx`（github 直连被墙时：`npm i https://ghfast.top/https://github.com/patch-gg/pixelfx/archive/refs/heads/main.tar.gz`），或直接拷贝 `src/core` + 你要的几个 `src/fx/*.js`。

## 五、注意事项

- 本目录的 git `origin` 已被本地脚本改成带 Token 的推送地址，脚本跑完可用
  `git remote set-url origin https://github.com/<你>/pixelfx.git` 还原成干净地址。
- 仓库自带 MIT 许可与 `NOTICE.md`（特效方法源自 Hugo Duprez / Sprite Fusion，`src/core/sim.js` 由其代码改写）。二次分发请保留署名。
- GitHub Pages 对纯静态站免费且无需备案；要绑自己的域名在 Settings → Pages → Custom domain。
- 画廊里 `github` / `claude code skill` 链接指向原作者仓库，想改成自己的仓库就编辑 `gallery/index.html` 后重新构建。
