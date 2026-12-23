import { mkdirSync, copyFileSync } from "node:fs";
mkdirSync("_build/site", {recursive: true});
for (const file of ["index.html","style.css","app.js","mark.svg"]) copyFileSync("web/"+file,"_build/site/"+file);
copyFileSync("_build/js/debug/build/bridge/bridge.js","_build/site/bridge.js");
