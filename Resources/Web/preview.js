"use strict";
const md = window.markdownit({html:false,breaks:true});
md.inline.ruler.before("escape","math",(s,silent)=>{
  let start=s.pos, source=s.src;
  let open=["$$","\\[","\\(","$"].find(del=>source.startsWith(del,start));
  if(!open)return false;
  let close=({"\\[":"\\]","\\(":"\\)"})[open]||open;
  let offset=start+open.length, end=source.indexOf(close,offset);
  while(end>=0 && source[end-1]==="\\")end=source.indexOf(close,end+close.length);
  if(end<=offset)return false;
  if(!silent){
    let token=s.push("equation","math",0);
    token.content=source.slice(offset,end);
    token.block=open==="$$" || open==="\\[";
  }
  s.pos=end+close.length;
  return true;
});
md.renderer.rules.equation=(tokens,i)=>katex.renderToString(tokens[i].content,
  {displayMode:tokens[i].block,throwOnError:false,trust:false,maxExpand:500,maxSize:12});
md.renderer.rules.image=(tokens,i,opts,env)=>{
  let key=tokens[i].attrGet("src"),src=env.images[key];
  return typeof src==="string" && src.startsWith("data:image/png;base64,")
    ? '<img src="'+src+'">' : '<em>Image unavailable</em>';
};
window.renderNote=(text,images)=>{
  document.querySelector("main").innerHTML=md.render(text,{images});
};
