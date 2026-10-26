// Solo identificadores de continuidad; nunca tokens, contraseñas ni datos del cuidado.
const EVENT_KEY='agecare-auth-event-v2',TAB_KEY='agecare-tab-session-v2';
export const sameSession=(a,b)=>Boolean(a&&b&&a.user_id===b.user_id&&a.session_id===b.session_id);
export function withSessionLock(work){
 return globalThis.navigator?.locks?.request ? navigator.locks.request('agecare-browser-session-v2',work) : work();
}
export function browserSession(onChange){
 if(typeof window==='undefined')return null;
 const parse=(storage,key)=>{try{return JSON.parse(storage.getItem(key));}catch{return null;}};
 const read=()=>parse(sessionStorage,TAB_KEY);
 const shared=()=>parse(localStorage,EVENT_KEY);
 let channel;try{channel=new BroadcastChannel('agecare-auth-v2');}catch{}
 const handle=()=>{const expected=read(),event=shared();if(!expected||!event)return;
  if((event.type==='login'&&!sameSession(expected,event))||(event.type==='logout'&&sameSession(expected,event)))onChange();
 };
 window.addEventListener('storage',event=>{if(event.key===EVENT_KEY)handle();});
 if(channel)channel.onmessage=handle;
 function publish(type,identity){const event={type,...identity,id:crypto.randomUUID()};try{localStorage.setItem(EVENT_KEY,JSON.stringify(event));}catch{}channel?.postMessage(event);}
 return {read,shared,check:handle,pin:value=>{try{if(value)sessionStorage.setItem(TAB_KEY,JSON.stringify(value));else sessionStorage.removeItem(TAB_KEY);}catch{}},publish,
 matches:identity=>{const event=shared();return !event || (event.type==='login'?sameSession(identity,event):!sameSession(identity,event));}};
}
