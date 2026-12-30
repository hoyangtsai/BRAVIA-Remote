(()=>{
function find(root,tag){let el=root.querySelector(tag);if(el)return el;for(let n of root.querySelectorAll('*'))if(n.shadowRoot&&(el=find(n.shadowRoot,tag)))return el} 
let last,undo=[],buttons=[];
function set(e,k,v){let old=e.style.getPropertyValue(k),p=e.style.getPropertyPriority(k);e.style.setProperty(k,v,'important');undo.push(()=>old?e.style.setProperty(k,old,p):e.style.removeProperty(k))}
function tick(){
 if(document.hidden && last?.isConnected)return;
 if(last?.isConnected&&onDashboard()&&buttons.length===20)return;
 if(last){while(undo.length)undo.pop()();last=null;buttons=[]}
 if(!onDashboard())return;
 let c=find(document,'hui-picture-elements-card');if(!c?.shadowRoot)return;
 buttons=[...c.shadowRoot.querySelectorAll('hui-image-element')];
 if(buttons.length!==20||buttons[17].shadowRoot?.querySelector('hui-image')?.title!=='更多功能')return;
 last=c;
 set(document.querySelector('home-assistant'),'visibility','hidden');
 for(let a=c.parentElement;a&&a!==document.body;a=a.assignedSlot||a.parentElement||a.getRootNode().host){
 for(let k of ['transform','contain','filter','perspective'])if(getComputedStyle(a)[k]!=='none')set(a,k,'none');
 set(a,'overflow','visible')
 }
 set(document.documentElement,'overflow','hidden');
 set(document.body,'background','#0a0a0d');
 for(let [k,v] of Object.entries({visibility:'visible',position:'fixed',top:'0',left:'50%',transform:'translateX(-50%)',width:'min(100vw,42.06vh)','z-index':'999','--ha-card-border-width':'0px'}))set(c,k,v);
}
setInterval(tick,450);tick();
window.addEventListener('keydown',e=>{
 if(!last?.isConnected||!onDashboard()||e.metaKey||e.altKey||e.ctrlKey||e.shiftKey||e.isComposing)return;
 let i={ArrowUp:4,ArrowRight:5,ArrowDown:6,ArrowLeft:7,Enter:8,Escape:9,' ':11}[e.key];
 if(i===undefined||e.composedPath().some(n=>n.isContentEditable||/INPUT|TEXTAREA|SELECT|DIALOG/.test(n.tagName)))return;
 let button=buttons[i];if(!button||button.getAttribute('style')===null)return;
 let label=button.shadowRoot?.querySelector('hui-image')?.title;
 if(label!==['電源','','','', '上','右','下','左','確認','返回','','播放／暫停'][i])return;
 e.preventDefault();e.stopImmediatePropagation();if(!e.repeat)button.shadowRoot.querySelector('div')?.click();
},true)
})()
