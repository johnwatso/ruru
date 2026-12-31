extension ConsolePage {
    static let bridge = #"""
        'use strict';
        const $=q=>document.querySelector(q), app=$('#app'), box=$('#box');
        let throttled=false, refreshed=0, dirty=false, pendingRefresh=false, disconnected=false, previous='', epoch=0;
        let leaseWindow=Infinity, navigating=false, submitted=false, renderedAt=0, receivedAt=0;
        function theme(value){
          document.documentElement.dataset.theme=['light','dark'].includes(value)?value:'system';
          if($('#appearance'))$('#appearance').value=document.documentElement.dataset.theme;
        }
        let consoleTheme='system';
        try{consoleTheme=localStorage.getItem('ruru.appearance')||'system'}catch{}
        // Fragments carry opaque, stable locators for authenticated reads. Node identities,
        // drafts, filters and other interaction state remain in this tab only.
        function locationRoute(){
          const match=/^#(Services|Manage|Choose|Overview|Activity|Monitors|Locations|Internet|Incidents|More|Remote%20Access|Users|Settings|Notifications|Passkeys|Storage|Audit%20Log)(?:\/([a-f0-9]{32}))?$/.exec(location.hash);
          const page=match?decodeURIComponent(match[1]):'Overview', ref=match?.[2]||'';
          return {page,ref,service:ref&&['Services','Manage','Activity'].includes(page)?'@'+ref:''};
        }
        let {page,service,ref}=locationRoute(), csrf='', busy=false, reading=false, last=0, delay=5000, timer, note;
        const routes=new Map();
        let position='', node='', check='', readiness=false, restore;
        history.scrollRestoration='manual';
        const address=()=>'#'+encodeURIComponent(page)+(ref?'/'+ref:'');
        function remember(replace){
          position=crypto.randomUUID();
          routes.set(position,{page,service,node,check,readiness,ref});
          if(routes.size>100)routes.delete(routes.keys().next().value);
          history[replace?'replaceState':'pushState']({key:position},'',address());
        }
        const fields=()=>[...app.querySelectorAll('#filter,.filters select,#range')];
        const disclosureKey=el=>el.dataset.record||JSON.stringify([el.closest('article')?.dataset.id,
          el.closest('section')?.querySelector('h2')?.textContent,el.querySelector('summary')?.textContent]);
        function context(){
          return {y:scrollY,values:fields().map(el=>el.value),
            open:new Set([...app.querySelectorAll('details[open]')].map(disclosureKey))};
        }
        function navigate(route,push){
          if(routes.has(position)&&!navigating)routes.get(position).context=context();
          ({page,service='',node='',check='',readiness=false,ref=''}=route);
          restore=route.context;
          if(push)remember(false);
          navigating=true;stale();refresh();
        }
        window.addEventListener('popstate',event=>{
          if(!csrf)return;
          const key=event.state?.key, route=routes.get(key);
          if(key===position&&location.hash===address())return;
          if(busy||dirty&&!confirm('Discard unsaved changes?')){
            history.pushState({key:position},'',address());return
          }
          if(box.open)box.close('cancel');
          navigate(route||locationRoute(),false);
          position=key||'';
          if(!route)remember(true);
        });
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
          routes.clear();readiness=false;position=node=check='';restore=undefined;({page,service,ref}=locationRoute());
          document.title='Ruru';tell('');epoch++; previous=''; throttled=disconnected=navigating=submitted=pendingRefresh=false; refreshed=0;
          csrf=''; last=0; dirty=false; app.classList.remove('old','past'); clearTimeout(timer); box.close(); box.replaceChildren();
          const login=$('#login').content;
          app.replaceChildren(login.cloneNode(true));
          login.querySelector('#invitation').replaceChildren();
          theme('system');checkInvitation();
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
          if(!r.ok){
            const error=Error(result.error||'Request declined. Review the current state.');
            error.status=r.status;throw error;
          }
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
        function filter(){
          const input=$('#filter');
          if(!input)return;
          const query=input.value.trim().toLowerCase();
          const category=$('.filters [name=category]')?.value||'All';
          const sort=$('.filters [name=sort]')?.value;
          const elements=app.querySelectorAll('[data-category],.serviceCard,#content .event:not([data-category] .event)');
          let count=0;
          for(const el of elements){
            const categoryOK=category==='All'||(el.dataset.category||'').split(' ').includes(category)
              ||Array.from(el.querySelectorAll('.badge')).some(b=>b.textContent===category);
            const label=el.matches('article')?el.dataset.name+' '+el.querySelector('p').textContent:el.textContent;
            el.hidden=!categoryOK||!label.toLowerCase().includes(query);
            if(!el.hidden)count++;
          }
          if($('#noResults'))$('#noResults').hidden=count!==0||(!query&&category==='All');
          if($('#closed'))$('#closed').hidden=category==='Open';
          for(const group of app.querySelectorAll('.location'))group.hidden=!group.querySelector('article:not([hidden])');
          if(sort)for(const group of app.querySelectorAll('.checks')){
            const items=[...group.children];
            const sorted=items.slice().sort((a,b)=>{
              const delta=sort==='status'?a.dataset.status-b.dataset.status:
                sort==='name'?0:b.dataset[sort]-a.dataset[sort];
              return delta||a.dataset.name.localeCompare(b.dataset.name);
            });
            if(items.some((item,i)=>item!==sorted[i]))group.append(...sorted);
          }
        }
        // One tab stop per strip. Samples represent observed checks, never elapsed minutes.
        function inspect(strip,index){
          const bars=strip.children;
          const at=Math.max(0,Math.min(index,bars.length-1));
          strip.querySelector('.inspected')?.classList.remove('inspected');
          const point=bars[at];
          point.classList.add('inspected');
          strip.setAttribute('aria-valuenow',at+1);
          strip.setAttribute('aria-valuetext',point.dataset.reading);
          const caption=strip.nextElementSibling;
          caption.hidden=true;
          caption.nextElementSibling.hidden=false;
          caption.nextElementSibling.textContent=point.dataset.reading;
        }
        function dismissReading(strip){
          const caption=strip.nextElementSibling;
          caption.hidden=false;
          caption.nextElementSibling.hidden=true;
          strip.querySelector('.inspected')?.classList.remove('inspected');
        }
        for(const event of ['pointermove','click'])document.addEventListener(event,e=>{
          const strip=e.target.closest('[data-strip]');
          if(!strip||event==='pointermove'&&e.pointerType!=='mouse')return;
          const box=strip.getBoundingClientRect();
          if(event==='click')strip.focus({preventScroll:true});
          inspect(strip,Math.floor((e.clientX-box.left)*strip.children.length/box.width));
        });
        document.addEventListener('pointerout',e=>{
          const strip=e.target.closest('[data-strip]');
          if(strip&&e.pointerType==='mouse'&&!strip.contains(e.relatedTarget)&&document.activeElement!==strip)dismissReading(strip);
        });
        document.addEventListener('focusin',e=>{
          if(e.target.matches('[data-strip]'))inspect(e.target,Number(e.target.getAttribute('aria-valuenow'))-1);
        });
        document.addEventListener('focusout',e=>{
          if(e.target.matches('[data-strip]'))dismissReading(e.target);
        });
        document.addEventListener('keydown',e=>{
          const strip=e.target.closest('[data-strip]');
          if(!strip)return;
          const i=Number(strip.getAttribute('aria-valuenow'))-1;
          const at={ArrowRight:i+1,ArrowUp:i+1,ArrowLeft:i-1,ArrowDown:i-1,Home:0,End:strip.children.length-1}[e.key];
          if(typeof at==='number'){e.preventDefault();inspect(strip,at)}
          if(e.key==='Escape')strip.blur();
        });
        function stale(){
          if(!last||!$('#fresh'))return;
          const now=performance.now(), elapsed=Math.max(now-last,Date.now()-renderedAt);
          const seconds=Math.floor(elapsed/1000);
          const delayed=throttled||Math.max(now-refreshed,Date.now()-receivedAt)>=15000;
          const expired=elapsed>=leaseWindow;
          const old=disconnected||delayed||expired||submitted;
          const past=old||seconds>=15;
          const outOfDate=form=>elapsed>=Number(form?.parentElement?.dataset.window)*1000;
          const confirm=$('#box [data-accept]');
          if(confirm){
            confirm.disabled=past||outOfDate(confirm.sourceForm)||confirm.hasAttribute('data-invalid');
            const explanation=confirm.disabled?'Evidence changed or expired. Cancel and review the latest state.':'';
            if($('#reviewStatus').textContent!==explanation)$('#reviewStatus').textContent=explanation;
          }
          app.classList.toggle('old',old);
          app.classList.toggle('past',past);
          $('#connection').textContent=disconnected?'Management disconnected':delayed?'Management delayed':'Management connected';
          $('#fresh').textContent=reading?'Refreshing…':seconds<6&&!past?'Just updated':'Updated '+seconds+'s ago';
          const message=past?'Last observation · '+new Date(renderedAt).toLocaleTimeString()+
            (disconnected?' · Connection lost. Retrying…':expired?' · Awaiting lease update.':
             submitted?' · Waiting for confirmation.':delayed?' · Refresh delayed.':' · Editing an earlier view.'):
            dirty?'Unsaved changes. Refresh to discard.':'';
          if($('#warning').textContent!==message)$('#warning').textContent=message;
          for(const b of app.querySelectorAll('form button[type=submit]')){
            const edited=b.form.classList.contains('edited');
            if(b.form.parentElement.hasAttribute('data-window')){
              b.form.parentElement.toggleAttribute('data-expired',outOfDate(b.form));
            }
            const disabled=b.form.dataset.action!=='logout'&&(navigating||old||outOfDate(b.form)||(past&&!edited)||b.form.classList.contains('changed'));
            if(b.disabled!==disabled)b.disabled=disabled;
          }
        }
        setInterval(stale,1000);
        function applyRange(){
          const range=$('#range')?.value;
          if(!range)return;
          let count=0;
          for(const entry of app.querySelectorAll('[data-ranges]')){
            entry.hidden=!entry.dataset.ranges.split(' ').includes(range);
            if(!entry.hidden)count++;
          }
          $('#rangeEmpty').hidden=count>0;
        }
        function render(html,force){
          const filters=fields(), prior=restore||context(), values=prior.values;
          const anchor=!force&&scrollY>20?[...app.querySelectorAll('[data-stable]')].find(el=>el.getBoundingClientRect().bottom>0):null;
          const offset=anchor?.getBoundingClientRect().top;
          const focused=filters.indexOf(document.activeElement);
          const caret=focused===0?filters[0].selectionStart:null;
          const pickerOpen=!force&&$('#serviceMenu')?.hidden===false;
          const pickerOffset=$('#serviceMenu')?.scrollTop;
          const active=document.activeElement;
          const reading=active.matches('[data-strip]')?active.getAttribute('aria-valuetext'):null;
          const activeArticle=active.closest('article')?.dataset.id;
          const open=prior.open;
          app.innerHTML=html;
          if(pickerOpen&&$('#serviceMenu')){setPicker(true);$('#serviceMenu').scrollTop=pickerOffset}
          let heading=$('#content h1');
          if(readiness&&$('#readiness')){
            $('#readiness').hidden=false;$('#topology').hidden=true;
            heading=$('#readiness h1');
          }else if(node){
            const panel=[...app.querySelectorAll('[data-panel]')].find(el=>el.dataset.panel===node);
            if(panel){
              panel.hidden=false;$('#topology').hidden=true;heading=panel.querySelector('h1');
            }else{node='';tell('The node is no longer listed. Review the current topology.')}
          }
          theme(consoleTheme);
          if(!force||restore){
            for(const el of app.querySelectorAll('details')){
              if(open.has(disclosureKey(el)))el.open=true;
            }
            fields().forEach((el,i)=>{
              if(values[i]!==undefined)el.value=values[i];
              if(!force&&i===focused){el.focus({preventScroll:true});if(caret!==null)el.setSelectionRange(caret,caret)}
            });
            if(!force&&reading){
              const strip=[...app.querySelectorAll('[data-strip]')].find(s=>s.dataset.strip===active.dataset.strip);
              if(strip){
                const index=[...strip.children].findIndex(b=>b.dataset.reading===reading);
                if(index>=0)strip.setAttribute('aria-valuenow',index+1);
                strip.focus({preventScroll:true});
              }
            }
            if(!force&&active.matches('button,summary')){
              const equivalent=[...app.querySelectorAll(active.tagName)].find(el=>
                (el.outerHTML===active.outerHTML||el.dataset.ref&&el.dataset.ref===active.dataset.ref&&el.dataset.page===active.dataset.page||el.dataset.node&&el.dataset.node===active.dataset.node||
                  el.closest('[data-record]')?.dataset.record&&el.closest('[data-record]').dataset.record===active.closest('[data-record]')?.dataset.record)&&!!el.closest('.picker')===!!active.closest('.picker')&&el.form?.dataset.target===active.form?.dataset.target&&el.closest('article')?.dataset.id===activeArticle);
              equivalent?.focus({preventScroll:true});
            }
          }else if(navigating){
            scrollTo(0,0);$('#content').focus({preventScroll:true});
          }
          filter();applyRange();
          if(restore){scrollTo(0,restore.y);restore=undefined}
          else if(anchor){
            const item=[...app.querySelectorAll('[data-stable]')].find(el=>el.dataset.stable===anchor.dataset.stable);
            if(item)scrollBy(0,item.getBoundingClientRect().top-offset);
          }else if(force&&(check||ref&&['Monitors','Incidents'].includes(page))){
            const target=[...app.querySelectorAll('[data-anchor]')].find(el=>ref?el.dataset.anchor===ref:el.dataset.id===check);
            if(target){
              target.tabIndex=-1;target.focus({preventScroll:true});target.scrollIntoView({block:'center'});
              const results=target.querySelector('[data-results]');
              if(results)results.open=true;
            }else tell('This item is no longer in the current view.');
          }
          document.title=(heading?.textContent||page)+' · Ruru';
        }
        async function refresh(force=true){
          if(reading){pendingRefresh ||= force; return}
          if(!force&&(busy||document.hidden))return schedule();
          reading=true;stale();
          const route={page,service}, generation=epoch, started=performance.now(), wall=Date.now();
          try{
            const result=await api('view',route);
            if(generation!==epoch||route.page!==page||route.service!==service||pendingRefresh)return;
            if(!position)remember(true);
            csrf=result.csrf; delay=5000; refreshed=started;receivedAt=wall;disconnected=throttled=false;
            if(!force&&!submitted&&!navigating&&(dirty||app.querySelector('form input:focus,form select:focus')||box.open||busy)){
              // Keep drafts local. Only let an edited form submit if the current server
              // render still offers that exact form, including target, fields and revision.
              if(previous===result.html){last=started;renderedAt=wall}
              const accepting=$('#box [data-accept]');
              if(!dirty&&!accepting)return;
              const template=document.createElement('template');
              template.innerHTML=result.html;
              const offered=[...template.content.querySelectorAll('form')];
              const forms=new Set(app.querySelectorAll('form.edited'));
              if(accepting?.sourceForm)forms.add(accepting.sourceForm);
              for(const f of forms){
                const copy=f.cloneNode(true);
                copy.removeAttribute('class');copy.querySelector('.formError')?.remove();
                for(const b of copy.querySelectorAll('button'))b.removeAttribute('disabled');
                const changed=!offered.some(g=>g.isEqualNode(copy));
                if(changed&&accepting?.sourceForm===f)accepting.dataset.invalid='';
                f.classList.toggle('changed',changed);
              }
              return;
            }
            if(force||navigating||submitted||previous!==result.html)render(result.html,navigating||(!previous)||dirty);
            previous=result.html;last=started;renderedAt=wall;dirty=navigating=submitted=false;
            leaseWindow=Math.min(Infinity,...[...app.querySelectorAll('[data-lease]')].map(el=>Number(el.dataset.lease)*1000));
          }catch(e){
            if(generation!==epoch)return;
            if(!csrf){
              app.innerHTML='<main class=loading><h1>Cannot reach Ruru</h1><p>Check the management connection.</p><button id=refresh>Retry</button></main>';
            }else{
              throttled=e.status===429;disconnected=!throttled;
              delay=Math.min(60000,delay*2);
            }
          }finally{
            reading=false;stale();
            if(pendingRefresh){pendingRefresh=false;refresh()}else schedule();
          }
        }
        function confirmAction(message,button){
          return new Promise(resolve=>{
            const title=document.createElement('h2'), text=document.createElement('p');
            const cancel=document.createElement('button'), accept=document.createElement('button');
            const switching=button?.form?.dataset.action==='switch';
            title.id='dialogTitle';title.textContent=switching?'Review handover':'Confirm action';text.textContent=message;
            const status=document.createElement('small');status.id='reviewStatus';status.setAttribute('role','status');
            accept.dataset.accept='';accept.sourceForm=button?.form;
            cancel.textContent='Cancel';cancel.onclick=()=>box.close('cancel');
            accept.textContent=button?.textContent.trim()||'Confirm';
            accept.className=button?.classList.contains('danger')?'danger':'primary';
            accept.onclick=()=>box.close('confirm');
            box.replaceChildren(title,text,status,cancel,accept);box.returnValue='';
            box.onclose=()=>{box.replaceChildren();resolve(box.returnValue==='confirm')};
            box.showModal();cancel.focus();stale();
          });
        }
        function show(head,text,secret=false,invitation=false){
          box.replaceChildren();
          const title=document.createElement('h2'), value=document.createElement(secret?'code':'p'),close=document.createElement('button');
          title.id='dialogTitle';title.textContent=head;value.textContent=text;close.textContent='Done';close.onclick=()=>box.close();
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
        function availability(result,form){
          const name=form.closest('article')?.dataset.name;
          show(name?'Availability · '+name:'Availability',result.periods?.length?
            'Recorded checks in hourly buckets. The first hour can overlap the start. Maintenance checks are included. Missing intervals have no samples. These counts cannot establish uptime.':
            'No stored observations available.');
          for(const period of result.periods||[]){
            const {label,checks,ok,unknown,latency}=period;
            const row=document.createElement('section'), title=document.createElement('h3');
            const counts=document.createElement('p');
            title.textContent=label+' · '+(checks+unknown)+' observations';
            counts.textContent=(checks+unknown)?ok+' passed · '+(checks-ok)+' failed · '+unknown+' unknown':'No observations';
            row.append(title,counts);
            if(checks+unknown){
              const svg='http://www.w3.org/2000/svg';
              const strip=document.createElementNS(svg,'svg');
              strip.setAttribute('class','coverage');strip.setAttribute('aria-hidden','true');
              let offset=0;
              for(const [key,n] of [['passed',ok],['failed',checks-ok],['unknown',unknown]]){
                if(!n)continue;
                const part=document.createElementNS(svg,'rect');
                part.setAttribute('class',key);
                part.setAttribute('x',100*offset/(checks+unknown)+'%');
                part.setAttribute('width',100*n/(checks+unknown)+'%');
                part.setAttribute('height',key==='passed'?'100%':key==='failed'?'40%':'65%');
                strip.append(part);offset+=n;
              }
              row.append(strip);
            }
            if(latency!=null){
              const metric=document.createElement('small');
              metric.textContent='Mean successful latency · '+latency+' ms';row.append(metric);
            }
            box.lastElementChild.before(row);
          }
        }
        async function run(fn,form){
          if(busy)return;
          const signingIn=!!$('#signin');
          busy=true;app.inert=true; tell(signingIn?'Waiting for your passkey…':'Working…',0);
          try{await fn()}
          catch(e){
            const message=e.name==='NotAllowedError'?'Passkey check cancelled or unavailable.':
              e.name==='Error'?e.message:signingIn?'Could not connect to Ruru. Check your connection and try again.':
              form?.dataset.action==='switch'?
                'Handover outcome unknown. Verify lease ownership before retrying.':'Connection interrupted. Review Activity before retrying.';
            if(form?.isConnected){
              const error=document.createElement('p');
              error.className='formError';error.setAttribute('role','alert');error.textContent=message;
              form.append(error);
            }
            if(e.name==='TimeoutError'||e.name==='TypeError'){disconnected=true;stale()}
            tell(message,10000);
          }finally{busy=false;app.inert=false;schedule()}
        }
        function setPicker(open){
          const menu=$('#serviceMenu');
          if(!menu)return;
          menu.hidden=!open;
          $('#servicePicker').setAttribute('aria-expanded',String(open));
        }
        document.addEventListener('keydown',e=>{
          if(e.key==='Escape'&&$('#serviceMenu:not([hidden])')){
            setPicker(false);$('#servicePicker').focus();
          }
        });
        document.addEventListener('focusin',e=>{
          if(!e.target.closest('.picker')&&$('#serviceMenu:not([hidden])'))setPicker(false);
        });
        document.addEventListener('click',e=>{
          if(e.target.closest('#servicePicker')){setPicker($('#serviceMenu').hidden);return}
          if($('#serviceMenu:not([hidden])'))setPicker(false);
          if(e.target.closest('.skip')){e.preventDefault();$('#content').focus();return}
          const b=e.target.closest('button'); if(!b||busy)return;
          if(b.hasAttribute('data-cancel-rename')){
            const editor=b.closest('.rename'), form=editor.querySelector('form');
            form.reset();form.classList.remove('edited','changed');
            form.querySelector('.formError')?.remove();
            dirty=!!app.querySelector('form.edited');
            editor.open=false;editor.querySelector('summary').focus();stale();
            if(!dirty)refresh(false);
            return
          }
          if(b.dataset.reveal){
            const part=document.getElementById(b.dataset.reveal);
            if(part){
              if(part.matches('details'))part.open=true;
              part.tabIndex=-1;part.focus({preventScroll:true});part.scrollIntoView({block:'center'});
            }
            return
          }
          if(b.hasAttribute('data-return')){history.back();return}
          if(b.dataset.inspect){
            if(dirty&&!confirm('Discard unsaved changes?'))return;
            navigate({page:'Services',service:b.dataset.inspect,ref:b.dataset.ref,readiness:true},true);return
          }
          if(b.dataset.node){navigate({page,service,ref,node:b.dataset.node},true);return}
          if(b.id==='refresh'||b.dataset.page){
            if(dirty&&!confirm('Discard unsaved changes?'))return;
            if(b.id==='refresh'){refresh();return}
            navigate({page:b.dataset.page,service:b.dataset.service,ref:b.dataset.ref,check:b.dataset.check},true);
            return;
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
          }).then(()=>{
            if(!box.open)(b.isConnected?b:$('#signin'))?.focus();
          });
        });
        document.addEventListener('submit',async e=>{
          e.preventDefault();
          const f=e.target, data=f.dataset;
          if(busy||box.open||!csrf||!last||f.querySelector('fieldset[disabled]'))return;
          const otherDraft=[...app.querySelectorAll('form.edited')].some(other=>other!==f);
          if(otherDraft&&data.action!=='history'&&!confirm('Continuing discards other unsaved changes. Continue?'))return;
          if(data.confirm&&!await confirmAction(data.confirm,e.submitter))return;
          stale();
          if(!f.isConnected||f.querySelector('button:disabled')||busy){
            tell('Refresh and review the current state before making changes.');return
          }
          f.querySelector('.formError')?.remove();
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
            if(data.action!=='logout'&&(disconnected||Date.now()-receivedAt>=15000&&data.action!=='validate'))
              throw Error('Refresh and review the current state before making changes.');
            const command={id:crypto.randomUUID(),action:e.submitter?.dataset.override||data.action,target:data.target||'',revision:data.rev||'',fields};
            const r=await apiOnce(command);
            tell(data.action==='history'?'':r.message||'Done.');
            if(r.options){await passkey(r.options,true);tell('Passkey added. Test it in a new sign-in.')}
            if(data.action==='history')availability(r,f);
            if(data.action==='validate')show('Backup review',r.message);
            if(r.secret)show(r.message||'Copy this now',r.secret,true,data.action==='adminInvite');
            if(r.file){
              const a=document.createElement('a');
              a.href=URL.createObjectURL(new Blob([decode(r.file)]));a.download=r.name;a.click();
              setTimeout(()=>URL.revokeObjectURL(a.href),5000);
            }
            if(data.action==='adminRename')f.closest('details').open=false;
            if(data.action.startsWith('logout')){history.replaceState(null,'','#Overview');locked()}
            else if(['history','testMonitor'].includes(command.action))return;
            else {submitted=true;stale();if(data.action==='removeService'){page='Choose';ref=service=node='';remember(true)} await refresh();}
          },f);
        });
        document.addEventListener('input',e=>{
          if(e.target.form){
            dirty=true;e.target.form.classList.add('edited');stale();
          }
          if(e.target.closest('.filters')||e.target.id==='filter')filter();
        });
        document.addEventListener('change',e=>{
          if(e.target.id==='range')applyRange();
          if(e.target.id==='appearance'){
            consoleTheme=e.target.value;
            theme(consoleTheme);
            try{localStorage.setItem('ruru.appearance',consoleTheme)}catch{}
          }
        });
        window.addEventListener('offline',()=>{disconnected=true;stale()});
        window.addEventListener('online',()=>{if(csrf){delay=5000;refresh(false)}});
        document.addEventListener('visibilitychange',()=>{if(document.hidden){clearTimeout(timer);box.close()}else if(csrf){stale();refresh(false)}else checkInvitation()});
        window.addEventListener('pagehide',locked);
        window.addEventListener('pageshow',()=>refresh());
        """#
}
