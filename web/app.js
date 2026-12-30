import { process_r, example } from "./bridge.js";
const $ = id => document.getElementById(id);
let source, meta, generation = 0;
const format = n => n.toLocaleString("zh-CN");
function run(input, op, args="") {
  const out = process_r(input,op,args,Number($("version").value),$("gzip").checked);
  if (out[0]) throw new Error(new TextDecoder().decode(out.subarray(1)));
  return out.subarray(1);
}
function element(tag, text, parent) {
  const el=document.createElement(tag);
  if (text != null) el.textContent=text;
  parent.append(el);
  return el;
}
function choice() {return Array.from($("body").querySelectorAll("input:checked"), el=>Number(el.value))}
function update() {
  const n=choice().length;
  const frame=meta.rows!=null;
  $("save").disabled=meta.workspace ? n!==1 : frame && n===0;
  $("note").textContent=meta.workspace ? "选择一个对象，提取为独立的 RDS 文件" :
    frame ? "已选 "+n+" 列 · 类型和行名将保留" : "可切换序列化版本和压缩方式";
}
function show(bytes,filename) {
  const data=JSON.parse(new TextDecoder().decode(run(bytes,"inspect")));
  meta=data; source=bytes;
  $("error").textContent="";
  $("name").textContent=filename;
  $("kind").textContent=(meta.workspace?"RDATA":"RDS")+"  /  XDR V"+meta.version+"  /  "+(meta.gzip?"GZIP":"RAW");
  for(const id of ["head","body","metrics"]) $(id).replaceChildren();
  const frame=meta.rows!=null;
  const items=meta.workspace ? meta.objects : frame ? meta.columns : [{name:"对象",value:meta.object,profile:meta.profile}];
  const counts=meta.workspace ? [["对象",items.length]] : frame ?
    [["行",meta.rows],["列",items.length],["NA",items.reduce((n,c)=>n+c.profile.na,0)],["NaN",items.reduce((n,c)=>n+c.profile.nan,0)]] :
    [["长度",meta.object.length],["NA",meta.profile.na],["NaN",meta.profile.nan]];
  for(const [name,n] of counts) {
    const el=element("div",null,$("metrics")); el.className="metric";
    element("b",format(n),el);element("span",name,el);
  }
  const h=element("tr",null,$("head"));
  const titles=meta.workspace ? ["","对象","类型","长度"] : ["","名称","类型","NA","NaN","有限值范围","前四项"];
  for(const title of titles) element("th",title,h);
  if(frame) {
    const all=element("input",null,h.firstChild);all.type="checkbox";all.checked=true;all.ariaLabel="全选";
    all.onchange=()=>{$("body").querySelectorAll("input").forEach(x=>x.checked=all.checked);update()};
  }
  items.forEach((item,i)=>{
    const row=element("tr",null,$("body"));
    const first=element("td",null,row);
    if (meta.workspace || frame) {
      const x=element("input",null,first);
      x.ariaLabel=item.name;x.value=i;x.name="entry";x.type=meta.workspace?"radio":"checkbox";
      x.checked=frame || i===0;
      x.onchange=()=>{if(frame) h.firstChild.firstChild.checked=choice().length===items.length;update()};
    }
    const cell=(v)=>element("td",v,row);
    cell(item.name);
    const cls=item.value.class.join(" / ")||item.value.storage;
    cell(item.value.s4 ? "S4 · "+cls : cls);
    if(meta.workspace){cell(format(item.value.length));return}
    const p=item.profile;
    cell(format(p.na));cell(format(p.nan));
    cell(p.min==null?"—":p.min+" … "+p.max);
    cell(p.samples.join("  ·  "));
  });
  update();
}
function error(e) {$("error").textContent="操作未完成，当前数据保持不变。"+e.message}
async function open(file) {
  if(!file)return;
  const id=++generation;
  try {
    if(file.size>67108864)throw new Error("文件超过 64 MiB");
    const bytes=new Uint8Array(await file.arrayBuffer());
    if(id===generation)show(bytes,file.name);
  } catch(e){if(id===generation)error(e)}
}
$("open").onclick=()=>$("picker").click();
$("picker").onchange=e=>{open(e.target.files[0]);e.target.value=""};
$("reset").onclick=()=>{generation++;show(example(),"observations.rds")};
$("zone").ondragover=e=>{e.preventDefault();$("zone").classList.add("drag")};
$("zone").ondragleave=()=>$("zone").classList.remove("drag");
$("zone").ondrop=e=>{e.preventDefault();$("zone").classList.remove("drag");open(e.dataTransfer.files[0])};
$("save").onclick=()=>{
  try {
    const selected=choice();
    const bytes=meta.workspace ? run(source,"extract",meta.objects[selected[0]].name) :
      meta.rows!=null && selected.length!==meta.columns.length ?
      run(source,"positions",JSON.stringify(selected)) : run(source,"rewrite");
    const a=document.createElement("a");
    a.href=URL.createObjectURL(new Blob([bytes],{type:"application/octet-stream"}));a.download="moonrds-export.rds";
    a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000);
    $("error").textContent="";
  }catch(e){error(e)}
};
$("reset").click();
