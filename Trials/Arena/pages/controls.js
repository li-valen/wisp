(()=>{const kind=e=>e.tagName==='A'?'link':e.tagName==='SELECT'?'popup':e.tagName==='INPUT'?'field':'button',seen=[];
for(const e of document.querySelectorAll('a,button,input,select')){const r=e.getBoundingClientRect();if(r.width<4||!e.offsetParent&&e.tagName!=='A')continue;
const name=(e.ariaLabel||e.labels?.[0]?.firstChild?.textContent||e.textContent||'').trim();seen.push({line:`${kind(e)} "${name}"${e===document.activeElement?' focused':''}`,kind:kind(e),name,x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2),w:Math.round(r.width),h:Math.round(r.height),isFocused:e===document.activeElement})}
return {title:document.title,controls:seen}})()
