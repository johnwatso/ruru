extension ConsolePage {
    static let bridge = #"""
        'use strict';
        const $=q=>document.querySelector(q), app=$('#app'), box=$('#box');
        let refreshed=0, dirty=false, pendingRefresh=false;
        let page=location.hash==='#Incidents'?'Incidents':'Overview', service='', csrf='', busy=false, reading=false, last=0, delay=5000, timer, note;
        function tell(text,timeout=6500){
          clearTimeout(note); $('#notice').textContent=text;
          if(timeout) note=setTimeout(()=>$('#notice').textContent='',timeout);
        }
        let invitationTimer, checkingSlot;
        async function checkInvitation(){
          clearTimeout(invitationTimer);
          const slot=$('#invitation');
          if(!slot||document.hidden||slot===checkingSlot)return;
          checkingSlot=slot;
          try {
            const response=await fetch('/invitation',{cache:'no-store',signal:AbortSignal.timeout(5000)});
            const html=response.ok?(await response.json()).html:'';
            if(!html)slot.replaceChildren();
            else if(!slot.firstElementChild)slot.innerHTML=html;
          }catch{slot.replaceChildren()}
          if(checkingSlot===slot)checkingSlot=null;
          if(slot.isConnected&&!document.hidden)invitationTimer=setTimeout(checkInvitation,10000);
        }
        function locked(){
          csrf=''; last=0; dirty=false; app.classList.remove('old','past'); clearTimeout(timer); box.close(); box.replaceChildren();
          const login=$('#login').content;
          app.replaceChildren(login.cloneNode(true));
          login.querySelector('#invitation').replaceChildren();
          checkInvitation();
        }
        const encode=buf=>btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g,'-').replace(/\//g,'_').replace(/=/g,'');
        const decode=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/')),c=>c.charCodeAt(0));
        async function api(path,data={}){
          const r=await fetch('/'+path,{method:'POST',credentials:'same-origin',cache:'no-store',
            headers:{'Content-Type':'application/json','X-Ruru':'1','X-Ruru-CSRF':csrf},body:JSON.stringify(data),
            signal:AbortSignal.timeout(path==='command'?115000:14000)});
          if(r.status===401 && path!=='finish' && path!=='enrol'){ locked(); throw Error('Sign in with your passkey.'); }
          const result=await r.json();
          if(r.status===428) {
            await passkey(result.options,false);
            return apiOnce(data);
          }
          if(!r.ok) throw Error(result.error||'Request declined. Review the current state.');
          return result;
        }
        function apiOnce(command){return api('command',command)}
        async function passkey(pk,create){
          if(!window.PublicKeyCredential||!isSecureContext) throw Error('Open Ruru on its secure HTTPS address.');
          pk.challenge=decode(pk.challenge);
          if(create){
            pk.user.id=decode(pk.user.id);
            pk.authenticatorSelection={residentKey:'required',requireResidentKey:true,userVerification:'required'};
            for(const entry of pk.excludeCredentials)entry.id=decode(entry.id);
          }
          const c=await navigator.credentials[create?'create':'get']({publicKey:pk});
          const response={};
          for(const key of ['attestationObject','clientDataJSON','authenticatorData','signature','userHandle']){
            if(c.response[key])response[key]=encode(c.response[key]);
          }
          return api('finish',{id:c.id,rawId:encode(c.rawId),type:c.type,response});
        }
        function schedule(){ clearTimeout(timer); if(csrf&&!document.hidden)timer=setTimeout(()=>refresh(false),delay); }
        function stale(){
          if(!last)return;
          const seconds=Math.floor((performance.now()-last)/1000), label=$('#fresh');
          if(!label)return;
          const old=performance.now()-refreshed>=15000;
          if(!old&&seconds>=15)label.title='Editing a previous view. Ruru checks for changes when you save.';
          label.textContent=seconds<6?'Updated just now':(old?'Stale · ':seconds>=15?'Editing · ':'Updated ')+seconds+'s ago';
          app.classList.toggle('old',old);
          app.classList.toggle('past',old||seconds>=15);
          for(const b of app.querySelectorAll('form button[type=submit]')) b.disabled=old;
        }
        setInterval(stale,1000);
        async function refresh(force=true){
          if(reading){pendingRefresh ||= force; return} if(!force&&(busy||document.hidden))return schedule();
          reading=true;
          const route={page,service};
          try{
            const result=await api('view',route);
            if(route.page!==page||route.service!==service)return;
            csrf=result.csrf; delay=5000; refreshed=performance.now();
            if(force||(!dirty&&!app.querySelector('details[open],form:focus-within,input:focus,select:focus')&&!box.open&&!busy)){
              const buttons=Array.from(app.querySelectorAll('button,summary'));
              const selected=buttons.indexOf(document.activeElement);
              app.innerHTML=result.html;
              if(!force&&selected>=0)app.querySelectorAll('button,summary')[selected]?.focus({preventScroll:true});
              last=refreshed;dirty=false;stale();
            }
          }catch(e){
            if(!csrf){if(!$('#signin'))locked()}
            else {delay=Math.min(60000,delay*2); tell('Refresh failed. Showing the last observation.');}
          }finally{reading=false; if(pendingRefresh){pendingRefresh=false;refresh()}else schedule();}
        }
        function show(head,text,secret=false,invitation=false){
          box.replaceChildren();
          const title=document.createElement('h2'), value=document.createElement(secret?'code':'p'),close=document.createElement('button');
          title.textContent=head;value.textContent=text;close.textContent='Done';close.onclick=()=>box.close();
          box.append(title);
          if(invitation){
            const help=document.createElement('p'),copy=document.createElement('button');
            help.textContent='Share this code privately with one person. Ask them to open '+location.origin+' and choose Set up with an invitation. You can revoke it on Users.';
            copy.textContent='Copy invitation';copy.className='primary';
            copy.onclick=async()=>{
              try{await navigator.clipboard.writeText(text);copy.textContent='Copied'}
              catch{copy.textContent='Select and copy the code above'}
            };
            box.append(help,value,copy);
          }else box.append(value);
          box.append(close);box.onclose=()=>box.replaceChildren();box.showModal();
        }
        async function run(fn){
          if(busy)return;
          busy=true;app.inert=true; tell('Working…',0);
          try{await fn()}
          catch(e){
            tell(e.name==='NotAllowedError'?'Passkey check cancelled or unavailable.':
                 e.name==='Error'?e.message:'Connection interrupted. Review Activity before retrying.',10000);
          }finally{busy=false;app.inert=false;schedule()}
        }
        document.addEventListener('click',e=>{
          const b=e.target.closest('button'); if(!b||busy)return;
          if(b.dataset.page){
            page=b.dataset.page;service=b.dataset.service||'';
            refresh();
            scrollTo(0,0);return;
          }
          if(b.id==='signin'||b.id==='register')run(async()=>{
            const create=b.id==='register',invitation=create?$('#token').value.trim():'';
            if(create)$('#token').value='';
            const begin=await api(create?'enrol':'login',create?{invitation}:{});
            if(create)$('#invitation')?.replaceChildren();
            const result=await passkey(begin.options,create);
            tell('');
            if(create){
              locked();
              if(result.digits)show('Compare '+result.digits,'Confirm these digits on the previous WebUI address, then sign in here.');
              else tell('Passkey created. Sign in with your new passkey.',10000);
            }else await refresh();
          });
        });
        document.addEventListener('submit',e=>{
          e.preventDefault();
          const f=e.target, data=f.dataset;
          if(!csrf||!last||performance.now()-refreshed>15000){tell('Refresh and review the current state before making changes.');return}
          if(data.confirm&&!confirm(data.confirm))return;
          run(async()=>{
            const fields={};
            for(const [k,v] of new FormData(f)){
              if(v instanceof File){
                if(!v.size)continue;
                if(data.action==='validate'||data.action==='restore'){
                  if(v.size>8000000) throw Error('Use host restore for backups over 8 MB.');
                  const bytes=new Uint8Array(await v.arrayBuffer());
                  fields.digest=encode(await crypto.subtle.digest('SHA-256',bytes));
                  if(data.action==='validate'){
                    for(let offset=0;offset<bytes.length;offset+=32768){
                      tell('Uploading '+Math.floor(100*offset/bytes.length)+'%',0);
                      await api('upload',{offset,bytes:btoa(String.fromCharCode(...bytes.subarray(offset,offset+32768)))});
                    }
                  }
                  continue;
                }
                if(v.size>45000)throw Error('This file exceeds the 45 KB upload limit.');
                fields[k]=encode(await v.arrayBuffer());
              }else fields[k]=v;
            }
            f.querySelectorAll('input[type=password]').forEach(el=>el.value='');
            const command={id:crypto.randomUUID(),action:e.submitter?.dataset.override||data.action,target:data.target||'',revision:data.rev||'',fields};
            const r=await apiOnce(command);
            tell(r.message||'Done.');
            if(r.options){await passkey(r.options,true);tell('Passkey added. Test it in a new sign-in.')}
            if(data.action==='validate')show('Backup review',r.message);
            if(r.secret)show(r.message||'Copy this now',r.secret,true,data.action==='adminInvite');
            if(r.file){
              const a=document.createElement('a');
              a.href=URL.createObjectURL(new Blob([decode(r.file)]));a.download=r.name;a.click();
              setTimeout(()=>URL.revokeObjectURL(a.href),5000);
            }
            if(data.action.startsWith('logout'))locked();
            else {if(data.action==='removeService'){page='Choose';service=''} await refresh();}
          });
        });
        document.addEventListener('input',e=>{
          if(e.target.form||e.target.id==='filter')dirty=true;
          if(e.target.id==='filter')for(const el of app.querySelectorAll('.event'))el.hidden=!el.textContent.toLowerCase().includes(e.target.value.toLowerCase());
        });
        document.addEventListener('visibilitychange',()=>{if(document.hidden){clearTimeout(timer);box.close()}else if(csrf)refresh(false);else checkInvitation()});
        window.addEventListener('pagehide',locked);
        window.addEventListener('pageshow',()=>refresh());
        """#
}
