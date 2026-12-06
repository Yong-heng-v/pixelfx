// 生成"无子目录"版本：index.html + app.js + style.css（字体内联成 data URI），方便用网页上传按钮一次性传完。
import { readFileSync, writeFileSync, mkdirSync, copyFileSync } from "node:fs";
import { join } from "node:path";

const G = "dist/gallery";
const OUT = "dist/flat";
mkdirSync(OUT, { recursive: true });

copyFileSync(join(G, "index.html"), join(OUT, "index.html"));
copyFileSync(join(G, "app.js"), join(OUT, "app.js"));

const font = readFileSync(join(G, "fonts", "PatchPixel-Regular.woff2")).toString("base64");
let css = readFileSync(join(G, "style.css"), "utf8");
css = css.replace(/url\(["']?fonts\/PatchPixel-Regular\.woff2["']?\)/g, `url(data:font/woff2;base64,${font})`);
if (css.includes("fonts/PatchPixel")) throw new Error("font url not inlined");
writeFileSync(join(OUT, "style.css"), css);

console.log("dist/flat:", ["index.html", "app.js", "style.css"].map((f) => `${f} ${(readFileSync(join(OUT, f)).length / 1024).toFixed(0)}KB`).join(", "));
