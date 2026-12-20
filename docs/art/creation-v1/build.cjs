const fs = require("node:fs");
process.chdir(__dirname);
const read = file => fs.readFileSync(file,"utf8").replace(/^\uFEFF/,"");
const layers = JSON.parse(read("manifest.json")).layers;
const assets = Object.fromEntries(Object.entries(layers).map(([key,layer]) => [
  key, "data:image/png;base64," + fs.readFileSync(layer.path).toString("base64")
]));
const html = read("creation.template.html").replace("__ASSETS__",()=>JSON.stringify(assets)).replace("__JS__",()=>read("creation.js"));
fs.writeFileSync(process.argv[2] || "creation.html",html);
