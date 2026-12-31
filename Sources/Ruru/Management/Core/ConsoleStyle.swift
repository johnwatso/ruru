extension ConsolePage {
    // These rules ship with the management listener. No remote fonts, icons or scripts.
    private static let darkPalette = """
        color-scheme:dark;--bg:#10121c;--paper:#1c1f2e;--rail:#191b2a;--in:#25283a;--line:#34384c;--edge:#727b96;
        --ink:#f2f4ff;--muted:#b0bad0;--accent:#b8a6ff;--wash:#35304f;--good:#63dab8;
        --bad:#ff949f;--warn:#ffca88;--focus:#cec1ff;--shadow:none
        """
    static let styles = """
        :root{
          color-scheme:light;--bg:#f6f7fb;--rail:#eff1f8;--paper:#fff;--in:#f2f4f9;--line:#e0e4ee;--edge:#8992a8;
          --ink:#191e34;--muted:#54617a;--accent:#6242ce;--brand:#6847d8;--wash:#f0ecff;
          --good:#06734e;--bad:#b1233d;--warn:#915300;--focus:#5530db;--shadow:0 2px 5px #16224706;
          --radius:1rem;--small:.65rem;--gap:1.15rem;--pad:1.35rem;--side:15.25rem;
          --icon:1.24rem;--control:2.5rem;--heavy:650;--speed:140ms;--header:4.4rem;
        }
        @media(prefers-color-scheme:dark){:root:not([data-theme=light]){\(darkPalette)}}
        :root[data-theme=dark]{\(darkPalette)}
        *{box-sizing:border-box;min-width:0}
        [hidden],.bottom,header .brand,.outdated,.past .observed{display:none}
        .past .outdated{display:inline;color:var(--warn)}
        .past :is(.health,.metric,.device,.lease,.badge,.authority,.history){--tone:var(--muted);filter:grayscale(1)}
        html{scroll-padding-block:7rem;accent-color:var(--brand);-webkit-text-size-adjust:100%}
        body{margin:0;background:var(--bg);color:var(--ink);font:1rem/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;overflow-wrap:anywhere;font-variant-numeric:tabular-nums}
        :focus-visible{outline:3px solid var(--focus);outline-offset:3px}
        .sr,.skip:not(:focus){position:absolute;width:1px;height:1px;clip-path:inset(50%);overflow:hidden}
        .skip:focus{position:fixed;top:1rem;left:1rem;z-index:10;background:var(--paper);padding:1rem}
        svg{flex:none;width:var(--icon);height:var(--icon);fill:none;stroke:currentColor;stroke-width:1.8;stroke-linejoin:round;stroke-linecap:round}
        h1,h2,h3,p,fieldset,form{margin:0}
        h1,h2,h3{line-height:1.22;letter-spacing:-.025em}
        h1{font-size:2rem;letter-spacing:-.045em}h2{font-size:1.12rem}h3{font-size:1rem}
        b,strong{font-weight:var(--heavy)}
        p,small,time{color:var(--muted);font-weight:430}
        p{font-size:.93rem;margin-block:.45rem}p:empty{display:none}
        time,small{font-size:.83rem}small{display:block;margin-top:.18rem}
        button,input,select,textarea{font:inherit;color:inherit;border:1px solid var(--line);border-radius:var(--small);max-width:100%;min-height:var(--control);padding:.48rem .85rem;background:var(--paper)}
        button,a,summary{cursor:pointer;touch-action:manipulation;font-weight:590;color:var(--accent);font-size:.91rem}
        button{display:inline-flex;align-items:center;justify-content:center;gap:.48rem;line-height:1.32;transition:background var(--speed),border-color var(--speed)}
        button:disabled{cursor:default}
        .primary{background:var(--brand);color:white;border-color:transparent}
        .danger{color:var(--bad);border-color:color-mix(in srgb,var(--bad) 35%,var(--paper))}
        .link{padding:.35rem .12rem;background:transparent;border:none}
        i{display:inline-grid;place-items:center;width:2.45rem;aspect-ratio:1;flex:none;background:var(--wash);color:var(--accent);border-radius:.78rem;font-style:normal}
        .good{--tone:var(--good)}.bad{--tone:var(--bad)}.warn{--tone:var(--warn)}.quiet{--tone:var(--muted)}.accent{--tone:var(--accent)}
        .badge,.access{display:inline-flex;gap:.36rem;align-items:center;padding:.29rem .64rem;font-size:.79rem;font-weight:620;border-radius:1rem;color:var(--tone);background:color-mix(in srgb,var(--tone) 9%,var(--paper))}
        .badge:before,#connection:before{content:"";display:inline-block;width:.44rem;height:.44rem;border-radius:50%;background:currentColor;flex:none}
        .row,.actions,.title,.empty,.health,.profile,header,footer,.brand,.connection b,.states,.authority{display:flex;align-items:center;gap:.7rem}
        .row,.actions,.title,.states,.authority{flex-wrap:wrap}.row,.title{justify-content:space-between}
        .actions,.states{gap:.46rem}.actions>form{max-width:100%}
        aside{position:fixed;inset:0 auto 0 0;width:var(--side);padding:1.4rem 1rem 1rem;background:var(--paper);border-right:1px solid var(--line);overflow:auto;display:flex;flex-direction:column;gap:1.3rem}
        .brand{font-weight:780;font-size:1.68rem;letter-spacing:-.055em;color:var(--ink)}
        aside .brand{padding-left:.6rem}.brand-dot{color:var(--accent)}
        .brand img{background:var(--brand);border-radius:28%;width:2.55rem;aspect-ratio:1;padding:.23rem;object-fit:contain}
        .navGroup+.navGroup{margin-top:1.4rem}
        nav button:has(.incidentCount){position:relative}
        .incidentCount{margin-left:auto;line-height:1.55;min-width:1.55em;padding-inline:.4em;border-radius:1rem;color:var(--bad);background:color-mix(in srgb,var(--bad) 11%,var(--paper));font-size:.76rem;font-weight:var(--heavy)}
        @media(max-width:59rem){
          .incidentCount{position:absolute;left:calc(50% + .38rem);top:.1rem;background:var(--bad);color:var(--paper);font-size:.7rem}
        }
        .navGroup>b{display:block;margin:.4rem .8rem .48rem;font-size:.7rem;letter-spacing:.105em;text-transform:uppercase;color:var(--muted)}
        nav button,.profile,footer button{border:none;background:none;color:var(--ink);font-weight:530}
        nav button,.profile{width:100%;justify-content:flex-start;text-align:left;gap:.78rem;min-height:2.75rem;margin:.13rem 0;font-size:.94rem}
        nav button svg{color:var(--muted)}
        nav .selected{background:var(--wash);color:var(--accent);font-weight:var(--heavy)}
        nav .selected svg{color:inherit}
        footer{margin-top:auto;border-top:1px solid var(--line);padding-top:.8rem;gap:0}
        footer button{padding:.55rem}.profile small{font-size:.75rem}
        main:not(.welcome){margin-left:var(--side);padding:0 max(1.6rem,3vw) 3rem}
        header,#content,#warning{max-width:82rem;margin-inline:auto}
        header{height:var(--header);border-bottom:1px solid var(--line);gap:1.15rem}
        .crumb:empty{display:none}
        .crumb{display:flex;align-items:center;gap:.65rem;color:var(--muted);font-size:.9rem;white-space:nowrap;overflow:hidden}
        .access,.crumb+.connection{margin-left:auto}
        .access{--tone:var(--warn);min-height:2rem;border:0}
        .access svg{width:1rem;height:1rem}
        .connection b{font-size:.81rem;gap:.4rem}.connection small{font-size:.76rem;margin:0}
        #connection:before{color:var(--good)}.old #connection:before{color:var(--warn)}
        header #refresh{width:var(--control);flex:none;padding:0;border:0;border-radius:50%;background:transparent;color:var(--muted)}
        header #refresh:is(:focus-visible,:active){background:var(--wash);color:var(--accent)}
        #warning:not(:empty){position:sticky;z-index:3;top:env(safe-area-inset-top);background:var(--paper);color:var(--warn);padding:.72rem 1rem;border-left:3px solid currentColor;font-size:.88rem;box-shadow:var(--shadow)}
        #content{display:grid;gap:var(--gap);padding-top:1.65rem;outline:none}
        #content>.title{margin-bottom:.32rem}
        h1 .link,#servicePicker{font:inherit;letter-spacing:inherit;color:inherit;text-align:left;gap:.85rem;padding:0}
        .picker{position:relative;max-width:100%}
        #servicePicker{background:none;border:0;border-radius:.4rem}
        #servicePicker>svg{color:var(--accent);transition:transform var(--speed)}
        #servicePicker[aria-expanded=true]>svg{transform:rotate(180deg)}
        #serviceMenu{position:absolute;left:0;top:calc(100% + .45rem);z-index:6;
          background:color-mix(in srgb,var(--paper) 93%,transparent);backdrop-filter:blur(24px);-webkit-backdrop-filter:blur(24px);
          border:1px solid var(--line);box-shadow:0 12px 38px #0f12222e;border-radius:1rem;
          width:min(21rem,calc(100vw - 3rem));max-height:min(26rem,55svh);overflow:auto;padding:.5rem}
        #serviceMenu button{padding:.65rem .75rem;margin:0;justify-content:space-between;min-height:2.75rem}
        #serviceMenu button span{text-align:left}
        #serviceMenu .chosen{color:var(--accent);background:var(--wash)}
        #serviceMenu .link{color:var(--accent);margin-top:.4rem}
        .serviceIcon{display:block;width:2.7rem;height:2.7rem;overflow:hidden;border-radius:.75rem;flex:none}
        .serviceIcon img{display:block;width:100%;height:100%;object-fit:contain}
        .serviceIcon img[src="/owl.png"]{background:var(--brand);padding:.24rem}
        /* The 144px SwiftBot asset includes a transparent 14px inset on each edge. */
        .serviceIcon img[src="/bot.png"]{transform:scale(calc(144 / 116))}
        .generic{display:grid;place-items:center;background:var(--in);color:var(--muted);--icon:1.42rem}
        .stack:not([hidden]),.nodePanel:not([hidden]){display:grid;gap:var(--gap);align-content:start}
        .nodePanel>.link{justify-self:start}
        .nodePanel .grid{align-items:start}
        #content:has(.nodePanel:not([hidden]))>section{display:none}
        .nodePanel code{padding:.25rem .5rem;max-width:100%}
        section,article,dialog,.empty,.metric,.more .navGroup,#content>details{
          background:var(--paper);border:1px solid var(--line);border-radius:var(--radius);padding:var(--pad);box-shadow:var(--shadow)
        }
        section>h2,section>.row:first-child:has(h2){margin-bottom:.8rem}
        .line{padding:.83rem 0;font-size:.92rem;border-bottom:1px solid var(--line)}
        .line:last-child{border:none;padding-bottom:0}.line>small{margin:0}
        .empty{gap:.9rem;flex-wrap:wrap}.empty>div{flex:1 1 9rem}section .empty{border:none;padding:.65rem 0;box-shadow:none;background:none}
        .grid,.checks{display:grid;gap:var(--gap);grid-template-columns:repeat(2,minmax(0,1fr))}
        .serviceCard:not([hidden]){display:grid;grid-template-columns:auto 1fr 1.2fr auto;text-align:left;width:100%;color:inherit;border:none;padding:1rem .2rem;gap:1rem}
        .serviceCard+.serviceCard{border-top:1px solid var(--line);border-radius:0}
        .serviceCard:last-child{padding-bottom:.25rem}.serviceCard b{font-size:1rem}.serviceCard>svg{color:var(--muted)}
        .event:not([hidden]){display:flex;gap:.85rem;align-items:center;padding:.75rem 0;font-size:.92rem}
        .event i{color:var(--tone);background:color-mix(in srgb,var(--tone) 9%,var(--paper))}
        .record{margin:0;border-bottom:1px solid var(--line)}
        .record:last-child{border:none}
        .record summary{list-style:none;display:flex;align-items:center;gap:.75rem;padding:0;color:var(--ink)}
        .record summary::-webkit-details-marker{display:none}
        .record summary:after{content:"";width:.36rem;height:.36rem;border:solid var(--muted);border-width:0 1.5px 1.5px 0;transform:rotate(45deg);flex:none;margin-right:.3rem}
        .record[open] summary:after{transform:rotate(225deg)}
        .record[open]>summary{margin:0}.record>small{padding:0 0 .8rem 2.84rem}
        .record .event{flex:1}
        .event span{flex:1}.event time{max-width:35%;text-align:right}.event i{width:2rem;--icon:1.08rem}
        .lease{display:flex;gap:1.45rem;margin-left:auto;font-size:.94rem}
        .lease small{margin:0;font-size:.79rem}
        .foot{border-top:1px solid var(--line);padding-top:1rem}
        .foot>div:first-child{flex:1 1 13rem;font-size:.91rem}
        .operational{color:var(--ink)}
        [data-window]{margin-top:.5rem}
        [data-expired]:after{content:"Refresh to verify takeover readiness.";font-size:.83rem;color:var(--warn)}
        .foot .danger{border-color:transparent;background:none}
        .foot .actions{justify-content:flex-end}
        .toggle{width:2.9rem;min-height:1.65rem;border-radius:1.5rem;padding:.18rem;background:var(--edge);border:none;justify-content:flex-start}
        .toggle:before{content:"";width:1.29rem;height:1.29rem;border-radius:50%;background:white}
        .toggle[aria-checked=true]{background:var(--brand);justify-content:flex-end}
        .filters{display:flex;gap:.85rem;align-items:end;flex-wrap:wrap}
        .filters label{margin:0;flex:1 1 7rem}.filters .search{position:relative;flex:4 1 15rem}
        .search input{padding-left:2.65rem}.search svg{position:absolute;left:.78rem;top:50%;transform:translateY(-50%)}
        .checks{grid-template-columns:repeat(auto-fit,minmax(min(21rem,100%),1fr));align-items:start}
        article p{margin-bottom:0}
        .history{display:flex;gap:3px;height:1.65rem;margin:1rem 0 .4rem}
        .history span{flex:1;border-radius:3px;background:var(--edge);height:55%;align-self:center}
        .history .Passed{background:var(--good);height:100%}
        .history .Failed{background:var(--bad);height:32%;align-self:end}
        .history .Cellular{background:var(--warn);height:72%}
        .coverage{display:block;width:100%;height:.78rem;stroke:none;border-radius:3px}
        .coverage .passed{fill:var(--good)}.coverage .failed{fill:var(--bad)}.coverage .unknown{fill:var(--edge)}
        .history{cursor:crosshair;position:relative;touch-action:manipulation}
        .history:before{content:"";position:absolute;inset:-.5rem 0}
        .history .inspected{outline:2px solid var(--ink);outline-offset:1px}
        .reading{color:var(--ink);font-variant-numeric:tabular-nums}
        .serviceCard{position:relative;align-items:center}
        .inspect{position:relative;border:0;background:transparent;padding:0;min-height:2rem}
        .inspect .badge:after{content:"›";font-size:1rem;line-height:.8}
        .recovery details{margin:0}.recovery summary{padding:.18rem 0;font-size:1rem}
        .assessment .line{display:grid;grid-template-columns:1fr auto;align-items:start;gap:.65rem}
        .assessment .line small{margin-top:.25rem}
        .assessment .badge{white-space:nowrap}
        .past .assessment .observed{display:none}
        .resource{text-align:left;color:inherit;justify-content:start;line-height:1.4}
        .resource:after{content:"";position:absolute;inset:0}
        .lease{font-variant-numeric:tabular-nums}
        small:empty{display:none}
        dialog section{margin-bottom:.7rem;box-shadow:none;padding:.85rem}
        dialog section h3{font-size:1rem}dialog section p{font-size:.84rem}
        #reviewStatus:not(:empty){color:var(--warn);margin-bottom:.75rem}
        @media(max-width:59rem){
          .lease{gap:1rem}
        }
        .location .checks{margin-top:.75rem}
        details{margin-top:.65rem}summary{padding:.58rem 0}
        details[open]>summary{margin-bottom:.6rem}
        fieldset{margin:0;border:none;padding:0}fieldset:disabled button{background:var(--in);color:var(--muted);border-color:var(--line)}
        .restriction{font-size:.75rem}.changed:after{content:"Updated on Mac. Refresh before editing.";display:block;color:var(--warn)}
        label{display:grid;gap:.32rem;margin:0 0 .9rem;color:var(--muted);font-size:.87rem;font-weight:570}
        input,select,textarea{width:100%;color:var(--ink);border-color:var(--edge);font-weight:440;font-size:1rem}
        .check,.appearance{display:flex;align-items:center;gap:.65rem}
        .appearance{justify-content:space-between;margin:0}.appearance select{width:auto}
        input[type=checkbox]{width:1.15rem;min-height:1.15rem;margin:0;flex:none}
        input[type=file]{padding:.45rem}
        :is(details,section)>form+form,section>p+form,section>form+details{margin-top:1rem}
        :is(details,section)>form:has(label)+form,:is(details,section)>form+form:has(label),form[data-action=restore]{padding-top:1rem;border-top:1px solid var(--line)}
        form.edited>button[type=submit]:last-child{border-color:var(--accent)}
        .loading{min-height:100svh;display:grid;place-items:center;padding:1rem;text-align:center;place-content:center;gap:1rem}
        .loading:after{content:"";height:6rem;width:min(22rem,86vw);background:var(--line);border-radius:var(--radius)}
        dialog{color:var(--ink);width:min(27rem,94vw);max-height:88dvh;overflow:auto;margin:auto}
        dialog::backdrop{background:#0d102488}dialog p,code{white-space:pre-wrap;margin:1rem 0}
        code{display:block;background:var(--in);padding:.9rem;border-radius:var(--small);user-select:all}
        dialog button+button{margin-left:.5rem}
        #notice:not(:empty){position:fixed;z-index:5;bottom:calc(5.7rem + env(safe-area-inset-bottom));left:50%;transform:translateX(-50%);border-radius:var(--small);background:var(--ink);color:var(--paper);padding:.8rem 1.1rem;width:max-content;max-width:90%;font-size:.93rem;white-space:pre-wrap;pointer-events:none}
        @media(hover:hover){
          header #refresh:hover{background:var(--wash);color:var(--accent)}
          button:enabled:hover{background:var(--in)}.primary:enabled:hover{background:#5336bb}
          nav button:hover,.profile:hover{background:var(--wash)}.link:hover,summary:hover{text-decoration:underline}
          .toggle:enabled:hover{box-shadow:0 0 0 3px var(--wash);background:var(--edge)}
          .toggle[aria-checked=true]:enabled:hover{background:var(--brand)}
        }
        @media(max-width:72rem){
          :root{--side:12.5rem;--pad:1rem;--gap:.9rem}aside{padding-inline:.7rem}
          main:not(.welcome){padding-inline:1.25rem}
        }
        @media(min-width:43.01rem) and (max-width:59rem){
          :root{--side:6.4rem}
          aside{padding:.65rem;gap:.75rem}aside .brand{padding:0;justify-content:center}
          aside .brand span,.navGroup>b,.crumb{display:none}footer{flex-direction:column}footer form button{min-height:2.75rem}
          aside nav button{flex-direction:column;gap:.16rem;padding:.46rem .2rem;font-size:.74rem;text-align:center}
          .navGroup+.navGroup{margin-top:.75rem;padding-top:.55rem;border-top:1px solid var(--line)}
          .profile{justify-content:center}.profile span{position:absolute;clip-path:inset(50%)}header:before{content:"Ruru";font-weight:750;font-size:1.2rem}
        }
        @media(max-width:43rem){
          :root{--side:0rem;--gap:.82rem;--control:2.75rem;--header:auto}
          aside,.crumb{display:none}
          main:not(.welcome){padding:env(safe-area-inset-top) max(.9rem,env(safe-area-inset-right)) calc(7rem + env(safe-area-inset-bottom)) max(.9rem,env(safe-area-inset-left))}
          header{flex-wrap:wrap;gap:.4rem .65rem;padding-block:.65rem}
          header .brand{display:flex;font-size:1.22rem;gap:.4rem;margin-right:auto}
          .brand img{width:2rem}.connection b,.connection small{font-size:.73rem}
          .access{order:4;margin:0;min-height:1.9rem;font-size:.75rem}
          .bottom{position:fixed;z-index:4;inset:auto 0 0;display:grid;grid-template-columns:repeat(5,minmax(0,1fr));padding:.35rem .35rem calc(.35rem + env(safe-area-inset-bottom));background:var(--paper);border-top:1px solid var(--line)}
          .bottom button{flex-direction:column;text-align:center;gap:.18rem;padding:.42rem .05rem;font-size:.74rem}
          #content{padding-top:1.1rem}h1{font-size:1.65rem}
          .title .actions,.foot .actions{width:100%}.title .actions>*,.foot .actions>*{flex:1 1 8rem}
          :is(.foot,.title) form button{width:100%}
          .serviceCard:not([hidden]){grid-template-columns:auto 1fr auto;gap:.65rem}.serviceCard>span:last-of-type{grid-area:2/1/3/4}
          .lease{margin-left:0;width:100%;gap:.55rem;justify-content:space-between}.authority{padding:.8rem}.event{gap:.55rem}
          .filters .search{flex-basis:100%}article .actions button{font-size:.85rem;padding-inline:.6rem}
          .toggle{min-width:3.1rem}.check,summary{min-height:2.75rem}
        }
        .spark{display:flex;gap:.7rem;align-items:center;margin-top:.48rem}
        .spark svg{color:var(--accent);width:6rem;height:1.5rem}
        .spark small{font-size:.77rem}
        .more button svg:last-child{margin-left:auto}
        .more .navGroup{padding:.7rem}
        #content>.link{justify-self:start}
        .past .incidentCount{display:none}
        .warningText{color:var(--warn)}
        #content:has(>.filters)>.line{padding:0;border:none}
        .checks>article{display:flex;flex-direction:column;height:100%}
        .checks:has(details[open])>article{height:auto}
        .checks>article[hidden]{display:none}
        article .actions{padding-top:1rem;margin-top:auto}
        article>[data-action=cancelWindow]{margin-top:.65rem}
        article .history{max-width:38rem}
        .loading button{justify-self:center}
        .loading:has(button):after{display:none}
        .row>form{max-width:100%}
        form:has(>label+label){max-width:46rem}
        form>button+button{margin:.4rem 0 .4rem .3rem}
        form button:disabled{cursor:not-allowed;color:var(--muted);background:var(--in)}
        .changed:after{font-size:.84rem}
        .formError{color:var(--bad)}
        @media(max-width:43rem){
          .access svg{width:1.2rem;height:1.2rem}
          .connection{flex:0 1 auto}.connection b{line-height:1.2}
          .toggle{position:relative}.toggle:after{position:absolute;content:"";inset:-.55rem 0}
        }
        @media(max-width:23rem){header .brand>span{display:none}.connection{flex-basis:6.7rem}}
        @media(orientation:landscape) and (max-height:31rem){
          aside{padding-left:max(.7rem,env(safe-area-inset-left))}
          main:not(.welcome){padding-right:max(1rem,env(safe-area-inset-right))}
        }
        ::selection{color:var(--ink);background:color-mix(in srgb,var(--accent) 35%,var(--paper))}
        html{caret-color:var(--accent);scrollbar-color:var(--edge) transparent;text-underline-offset:.2em}
        .brand{letter-spacing:-.04em}
        h1{letter-spacing:-.035em}h2{font-size:1.24rem;font-weight:670}
        aside{background:var(--rail)}
        nav .selected{box-shadow:inset 0 1px 0 #ffffff0d}
        .incidentCount{background:color-mix(in srgb,var(--warn) 8%,var(--rail));color:var(--warn)}
        header{border:none;height:auto;min-height:3.25rem;padding-block:.5rem;gap:.7rem}
        header #refresh,.title .actions button,#range{background:var(--paper);border:1px solid var(--line);border-radius:1.4rem;box-shadow:inset 0 1px 0 #ffffff12,0 2px 4px #13183a08}
        header #refresh{width:2.3rem;min-height:2.3rem}
        .connection{display:flex;align-items:center;gap:.8rem}
        .connection b,.connection small{color:var(--muted);font-weight:510;font-size:.79rem}
        #content{padding-top:.35rem}
        #content>.title{margin-bottom:.1rem}
        .title h1{max-width:100%}
        .title .actions button{padding-inline:1rem}
        .title .actions button:not(:disabled){color:var(--ink)}
        .title .actions svg{--icon:1.05rem;color:var(--accent)}
        .title .actions button:last-child:not(:disabled):hover,header #refresh:hover{background:var(--wash)}
        .overviewTitle{justify-content:flex-start;gap:1rem}
        .summaryTone h2{font-size:.9rem;letter-spacing:0;font-weight:580;color:var(--tone)}
        .facts{display:flex;align-items:stretch;flex-wrap:wrap;gap:.55rem 0;background:var(--paper);padding:.9rem .25rem;border:1px solid var(--line);border-radius:var(--radius)}
        .indicator{padding:.32rem .9rem;display:block;text-align:left;flex:1 1 9rem;color:var(--ink);border-radius:0;font-weight:640}
        .indicator+.indicator{border-left:1px solid var(--line)}
        .indicator:first-child{flex-grow:1.12}.indicator small{margin:.28rem 0 0 1.03rem}
        .dot,.pathPoint{display:flex;align-items:center;gap:.53rem}
        .dot:before,.pathPoint:before,.pin{content:"";width:.5rem;height:.5rem;border-radius:50%;background:var(--tone);flex:none}
        .dot{color:var(--ink)}
        .person{position:relative}.person .row>span{flex:1 1 10rem}
        .person:has(.rename) .row{padding-right:6.25rem}
        .person .rename{margin:0}
        .person .rename summary{position:absolute;right:0;top:.9rem;min-height:2.75rem;display:flex;align-items:center}
        .person .rename summary::-webkit-details-marker{display:none}
        .person .rename[open] summary{color:var(--muted)}
        .person .rename form{margin-top:.8rem;display:inline-flex;flex-wrap:wrap;gap:.6rem;align-items:end;max-width:100%}
        .person .rename label{width:min(20rem,100%);margin:0}
        .person .rename .link{margin-inline:.8rem}
        .person .rename .formError{flex-basis:100%}
        .person+.person{margin-top:.25rem}
        .person+small{margin-top:1rem}
        @media(max-width:43rem){
          .person:has(.rename) .row{padding-right:0}
          .person:has(.rename) .row>span{flex-basis:100%;padding-right:6rem}
          .person .rename form{display:flex;align-items:start}
          .person .rename .link{margin-left:0}
        }
        .setupGuide{padding-block:1.6rem}
        .setupGuide p{max-width:66ch;margin-bottom:1rem}
        .setupStep{width:100%;text-align:left;color:var(--ink);justify-content:start;padding:.85rem .1rem;gap:1rem}
        .setupStep>svg{margin-left:auto;color:var(--muted)}
        .setupStep+.setupStep,.issue+.issue,.signal+.signal{border-top:1px solid var(--line);border-radius:0}
        .attention{padding-block:1rem}
        .attention h2{font-size:1.09rem;margin:0 0 .24rem}
        .urgent{background:color-mix(in srgb,var(--bad) 5%,var(--paper));border-color:color-mix(in srgb,var(--bad) 25%,var(--line))}
        .issue{display:grid;grid-template-columns:auto 1fr auto;align-items:center;gap:.82rem;padding:.62rem 0;font-size:.94rem}
        .issue:last-child{padding-bottom:.2rem}.issue i{width:2.15rem;color:var(--tone);background:color-mix(in srgb,var(--tone) 11%,transparent)}
        .issue small{line-height:1.45}.issue .link{font-size:.86rem}
        .comparison{padding-block:1rem}
        .comparison .serviceCard:not([hidden]),.columns{display:grid;grid-template-columns:1.45fr 1fr 1fr .88fr;gap:.8rem;padding:.64rem .05rem;font-size:.92rem}
        .comparison .serviceCard:not([hidden]){border-top:1px solid var(--line)}
        .columns{font-size:.8rem;color:var(--muted);font-weight:530;padding-top:.15rem}
        .comparison .dot{font-size:.91rem;font-weight:540}
        .comparison .resource{gap:.74rem}
        .comparison .serviceIcon{width:2.18rem;height:2.18rem;border-radius:.65rem;background-color:var(--wash);color:var(--accent);--icon:1.15rem}
        .comparison .solo{grid-column:1/-1;display:flex;align-items:center;justify-content:space-between;gap:.35rem 1rem;flex-wrap:wrap;color:var(--muted);font-size:.86rem}
        .comparison .solo:last-child{margin-top:-.2rem}
        .panorama{display:grid;grid-template-columns:1.42fr 1fr;gap:var(--gap);align-items:start}
        section:has(.signal)>.row{margin-bottom:.15rem}
        section:has(.signal)>.row+small{margin-bottom:.55rem}
        .signal{position:relative;display:grid;grid-template-columns:1fr auto;gap:.2rem .6rem;padding:.67rem 0;align-items:center}
        .signal:last-child{padding-bottom:.12rem}
        .signal .resource{padding:0;min-height:2.2rem}
        .signal b{font-size:.96rem}
        .signal .strip{grid-column:1/-1}
        .signal .strip small{font-size:.79rem}
        .signal .strip button{position:relative}
        .strip .history{margin:.44rem 0 .36rem;height:1.33rem}
        .history .Maintenance{background:transparent;border:1px dashed var(--edge);height:86%}
        .history .Degraded{background:var(--warn);height:72%}
        .serviceAlert{display:flex;align-items:center;gap:1.25rem;justify-content:space-between;padding:1.58rem;
          background:color-mix(in srgb,var(--tone) 9%,var(--paper));border-color:color-mix(in srgb,var(--tone) 28%,var(--paper))}
        .serviceAlert h2{font-size:clamp(1.36rem,1.92vw,1.72rem)}
        .serviceAlert p{font-size:1rem;line-height:1.45;color:color-mix(in srgb,var(--tone) 22%,var(--ink));margin:.55rem 0 0;max-width:68ch}
        .serviceAlert button{flex:none;padding:.72rem 1.25rem;border:1px solid transparent;border-radius:.85rem;
          background:var(--tone);color:var(--paper);font-weight:660;box-shadow:inset 0 1px 0 #ffffff20,0 2px 4px #1113200d}
        .serviceAlert button:enabled:hover{background:color-mix(in srgb,var(--tone) 88%,var(--ink));text-decoration:none}
        .vitals{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:.85rem}
        .vital{display:flex;flex-direction:column;align-items:stretch;text-align:left;justify-content:start;gap:.48rem;
          color:var(--ink);padding:1.18rem 1.35rem;border-radius:var(--radius)}
        .vital>span:first-child{color:var(--muted);font-size:.74rem;letter-spacing:.085em;text-transform:uppercase;font-weight:660}
        .vital .dot{font-size:clamp(1.2rem,1.64vw,1.56rem);letter-spacing:-.022em;line-height:1.18;margin-top:.56rem}
        .vital .dot:before{width:.66rem;height:.66rem}
        .vital small{font-size:.9rem;line-height:1.43}
        .vital:enabled:hover{border-color:color-mix(in srgb,var(--accent) 52%,var(--line))}
        .path .row .link,.panorama .link:not(.resource){font-size:.86rem}
        .pathPoint{color:var(--ink);background:none;padding:0;border:none;font-size:.97rem;position:relative;
          width:100%;min-height:2.65rem;text-align:left;font-weight:610;gap:.85rem}
        .pathPoint span{flex:1}
        .pathPoint small{margin:0;color:var(--tone);font-size:.87rem;max-width:50%;text-align:right;font-weight:550}
        .pathPoint svg{width:.92rem;color:var(--muted);margin-left:-.58rem}
        .pathPoint:before{width:.7rem;height:.7rem}
        .pathPoint+.pathPoint:after{content:"";position:absolute;left:.31rem;bottom:calc(50% + .57rem);height:1.48rem;border-left:2px solid var(--line)}
        .pathPoint:nth-child(3):after{border-left-style:dashed}
        .alternate{border-top:1px solid var(--line);padding-top:.24rem;margin-top:.28rem}
        .alternate .pathPoint:after{display:none}
        .path>small{margin-top:.6rem;line-height:1.46}
        .serviceControls .foot{padding-bottom:.7rem}
        .serviceControls details,.reports details{border-top:1px solid var(--line);margin:0;padding-block:.2rem}
        .reports{padding-block:.62rem}.reports details{border:0}
        .reports summary{font-size:1rem;color:var(--ink)}
        .moment{margin:0;position:relative;--clock:4.5rem}
        .moment summary{display:grid;grid-template-columns:var(--clock) .6rem 1fr;gap:.95rem;
          padding:.74rem 0;list-style:none;color:var(--ink);font-size:.96rem;font-weight:560;text-align:left}
        .moment summary::-webkit-details-marker{display:none}
        .moment summary:hover,.link.indicator:hover{text-decoration:none}
        .moment summary:hover b,.moment[open] summary b{color:var(--accent)}
        .moment time{white-space:nowrap;font-variant-numeric:tabular-nums;font-weight:550;font-size:.83rem;line-height:1.65}
        .moment time small{white-space:normal;font-size:.72rem;line-height:1;margin:0}
        .moment summary small{font-weight:440;line-height:1.45}
        .moment .pin{margin-top:.38rem;width:.6rem;height:.6rem}
        .moment:has(~.moment:not([hidden])):after{content:"";position:absolute;top:1.95rem;height:calc(100% - 1.1rem);left:calc(var(--clock) + 1.2rem);border-left:2px solid var(--line);pointer-events:none}
        .moment[open]>summary{margin:0}
        .provenance{padding:0 0 .8rem calc(var(--clock) + 2.5rem)}
        .provenance small{color:var(--ink);padding:.4rem 0}
        #range{width:auto;padding:.45rem .7rem;font-size:.88rem;min-height:2.1rem;color:var(--accent);
          background:var(--in);font-weight:560}
        .feedFoot{border-top:1px solid var(--line);padding-top:.65rem;margin-top:.8rem}
        .feedFoot .link{min-height:2rem}
        .past .observed,.past .comparison .solo{display:none}
        .past .moment,.past .path,.past .reports,.past .signal{filter:grayscale(1)}
        @media(min-width:59.01rem){
          :root{--side:13.95rem}
          aside{padding:1.65rem .87rem .9rem;gap:1.75rem}
          .navGroup+.navGroup{margin-top:2.5rem}
          .brand img{width:2.7rem}
          nav button{min-height:2.6rem}
          header:not(:has(.crumb:empty)){justify-content:flex-start}
          header .crumb:not(:empty){margin-right:auto}
          .crumb .link{min-height:2.2rem;font-size:.86rem}
          main:not(.welcome){padding-inline:clamp(1.55rem,2.8vw,2.8rem)}
          header,#content,#warning{max-width:83rem}
        }
        @media(max-width:75rem){
          .panorama{grid-template-columns:1.15fr 1fr}
          .vital{padding:1rem}
          .comparison .serviceCard:not([hidden]),.columns{grid-template-columns:1.25fr 1fr 1fr 1fr}
          .facts .indicator{padding-inline:.65rem;flex-basis:8rem;font-size:.84rem}
          .indicator small{font-size:.79rem}
          .moment{--clock:4.2rem}.moment summary{font-size:.9rem;gap:.53rem}
          .moment time{font-size:.77rem}
          .moment:has(~.moment:not([hidden])):after{left:calc(var(--clock) + .77rem)}
        }
        @media(max-width:67rem){
          .panorama{grid-template-columns:1fr}
          .indicator small{margin-left:0}
          .facts .indicator{flex:1 1 30%}
          .vital{padding:.95rem}
          #content:has(#topology) .panorama{grid-template-columns:1fr 1fr}
        }
        @media(max-width:59rem){
          .connection{margin-left:auto}
          .connection small{display:none}
          .title .actions button{min-height:2.75rem}
          #content:has(#topology) .panorama{grid-template-columns:1fr}
          .serviceAlert{padding:1.25rem}
          .serviceAlert p{font-size:.92rem}
          .serviceAlert button{padding-inline:.9rem}
          .comparison .serviceCard:not([hidden]),.columns{gap:.5rem;grid-template-columns:1.22fr .85fr 1fr 1fr}
          .comparison .serviceCard .resource{gap:.44rem}
          .comparison .serviceIcon{display:none}
          .comparison .solo{gap:.45rem}
          .vitals{gap:.54rem}
        }
        @media(max-width:43rem){
          .bottom{grid-template-columns:repeat(5,minmax(0,1fr));background:color-mix(in srgb,var(--rail) 91%,transparent);
            -webkit-backdrop-filter:blur(20px);backdrop-filter:blur(20px);box-shadow:0 -3px 18px #1516330b}
          .bottom button{font-size:.68rem;min-height:3.15rem}
          .bottom button svg{--icon:1.3rem}
          .connection{margin:0}
          header #refresh{min-height:2.75rem;width:2.75rem}
          #content{padding-top:.75rem}
          .title .actions button{width:100%;font-size:.88rem}
          .facts{padding:.32rem .65rem;display:grid;grid-template-columns:1fr 1fr;gap:0}
          .facts .indicator{border:0;padding:.7rem .36rem}
          .facts .indicator:first-child:nth-last-child(odd){grid-column:1/-1}
          .indicator small{margin-left:1rem;margin-top:.23rem}
          .issue{grid-template-columns:auto 1fr;gap:.02rem .6rem;align-items:start}
          .issue .link{grid-column:2;justify-self:start;padding:0}
          .issue i{width:1.8rem;--icon:1rem}
          .comparison .columns{display:none}
          .comparison .serviceCard:not([hidden]){grid-template-columns:1fr auto;gap:.52rem;padding-block:.84rem}
          .comparison .serviceCard>span:last-of-type{grid-area:auto}
          .comparison .serviceCard .resource{grid-column:1/-1;gap:.7rem}
          .comparison .serviceCard .serviceIcon{display:grid}
          .comparison .serviceCard>span:nth-child(3){display:flex;flex-direction:column;grid-area:3/1/4/3;align-items:start}
          .comparison .serviceCard>span:nth-child(3) .sr{display:contents;color:var(--muted)}
          .comparison .serviceCard>span:nth-child(4){grid-area:2/2;justify-self:end}
          .comparison .solo{font-size:.8rem}
          .past .comparison .serviceCard>span.observed{display:none}
          .signal .strip .history{gap:2px;margin-block:.66rem;height:1.55rem}
          .signal .resource{min-height:2.75rem}
          .vitals{grid-template-columns:1fr;gap:0;border:1px solid var(--line);border-radius:var(--radius);background:var(--paper)}
          .vital{border:none;flex-direction:row;display:grid;grid-template-columns:1fr 1.25fr;padding:1rem;align-items:center}
          .vital+.vital{border-top:1px solid var(--line);border-radius:0}
          .vital>span:first-child{font-size:.77rem;text-transform:none;letter-spacing:0}
          .vital .dot{font-size:1rem;margin:0;gap:.45rem}
          .vital .dot:before{width:.5rem;height:.5rem}
          .vital small{grid-column:1/-1;font-size:.83rem;margin-top:0}
          .serviceAlert{flex-direction:column;align-items:start;gap:1rem;padding:1.15rem}
          .serviceAlert button{min-height:2.75rem;padding-inline:1.2rem}
          .serviceControls .actions button{width:100%}
          .moment time{font-size:.75rem}
          .moment .pin{width:.5rem;height:.5rem}
          .moment:has(~.moment:not([hidden])):after{left:calc(var(--clock) + .73rem)}
          .moment{--clock:4rem}
          .provenance{padding-left:1.25rem}
        }
        .path{padding-block:.88rem 1.1rem}
        .path>.row:first-child:has(h2){margin-bottom:.35rem}
        .path>small{font-size:.79rem}
        .pathPoint{min-height:2.4rem}
        .pathPoint+.pathPoint:after{height:1.28rem}
        #topology section:has(.signal){padding-block:.85rem 1.1rem}
        #topology .signal{padding-top:.2rem}
        .vital:last-child{border-bottom-left-radius:var(--radius);border-bottom-right-radius:var(--radius)}
        .facts:has(.indicator:only-child){background:none;border:none;padding:0}
        .facts .indicator:only-child{color:var(--ink);width:auto;flex:none;display:flex;gap:.65rem;padding:0}
        .facts .indicator:only-child small{margin:0}
        .indicator:enabled:hover,.resource:enabled:hover{background:none;color:var(--accent)}
        .indicator:enabled:hover .dot{color:var(--accent)}
        .signal .resource:after{bottom:auto;height:3.2rem}
        .strip .history,.signal .strip{position:relative}
        .pathPoint:focus-visible{outline-offset:2px}
        .serviceAlert{padding-block:1.26rem}
        .signal .strip .history{max-width:32rem}
        @media(pointer:coarse){
          .pathPoint,button.link,.inspect,.title .actions button,nav button,summary,#range{min-height:2.75rem}
          .pathPoint+.pathPoint:after{height:1.58rem}
        }
        @media(min-width:68rem){
          .pathPoint{min-height:2.24rem}
          .pathPoint+.pathPoint:after{height:1.13rem}
          .vital{padding-block:1rem}
          .vital small{font-size:.875rem}
          .vital .dot{margin-top:.35rem}
          .serviceAlert{padding-block:1.3rem}
          #topology .panorama{grid-template-columns:1.55fr 1fr}
        }
        @media(max-width:43rem){
          .comparison .row h2{font-size:1.08rem}
          .comparison .row .link{font-size:.8rem;gap:.25rem}
          .comparison .row .link svg{width:.86rem}
          .comparison>.row:first-child:has(h2){gap:.32rem;margin-bottom:.26rem}
          .pathPoint{min-height:2.75rem}
          .pathPoint+.pathPoint:after{height:1.58rem}
          .vital{background:transparent}
          .facts .indicator:only-child{justify-content:start}
        }
        @media(prefers-reduced-motion:no-preference){
          .moment[open] .provenance{animation:reveal .18s cubic-bezier(.18,.8,.15,1)}
          @keyframes reveal{from{opacity:.3;transform:translateY(-.25rem)}}
        }
        \(loginStyles)
        @media(prefers-reduced-motion:reduce){:root{--speed:0ms}}
        """

    private static let loginStyles = """
        .welcome{
          position:relative;display:grid;place-items:center;min-height:100dvh;overflow:clip;text-align:center;
          padding:calc(5rem + env(safe-area-inset-top)) max(1.25rem,env(safe-area-inset-right))
                  calc(5rem + env(safe-area-inset-bottom)) max(1.25rem,env(safe-area-inset-left));
          background:light-dark(#fdfdff,#101019)
        }
        .signInPanel{width:100%;isolation:isolate}
        .loginArt{
          position:relative;display:grid;place-items:center;pointer-events:none;
          font-size:min(3.6vw,1rem);height:10em;margin:0 auto 2.1em
        }
        .loginOwl{
          width:11.25em;height:auto;stroke:none;filter:drop-shadow(0 7px 7px #43229324)
        }
        .loginOwl .lucide-shield-check{
          transform-origin:12px 12px;transform:rotate(6deg);filter:drop-shadow(0 1px .8px #49166545)
        }
        .loginConnections{
          position:absolute;z-index:-1;width:clamp(64rem,108vw,115rem);height:auto;stroke:none;
          --wire:light-dark(#dedfeb,#303044);
          mask-image:linear-gradient(90deg,transparent,#000 19%,#000 81%,transparent)
        }
        .loginConnections .wire{stroke:var(--wire);stroke-width:1.45}
        .loginConnections .socket{fill:light-dark(#fdfdff,#191927);stroke:var(--wire);stroke-width:1.5}
        .leftWires>g:nth-child(1){color:#a15af5;--timing:7.4s -.8s}
        .leftWires>g:nth-child(2){color:#8060f0;--timing:10.6s -4s}
        .leftWires>g:nth-child(3){color:#667aff;--timing:9.6s -2.3s}
        .leftWires>g:nth-child(4){color:#539afe;--timing:8.4s -6.6s}
        .leftWires>g:nth-child(5){color:#4dc0ea;--timing:7.7s -4.2s}
        .rightWires>g:nth-child(1){color:#ffad4d;--timing:7.5s -3.8s}
        .rightWires>g:nth-child(2){color:#ff885c;--timing:9s -2.1s}
        .rightWires>g:nth-child(3){color:#fe6c91;--timing:9.3s -6.2s}
        .rightWires>g:nth-child(4){color:#d364ea;--timing:10.2s -.8s}
        .rightWires>g:nth-child(5){color:#9a67f7;--timing:8.6s -5.6s}
        .loginConnections .pulse use{stroke:currentColor;opacity:0}
        .loginConnections .trail{stroke-dasharray:14 130;--offset:0px;--alpha:.2}
        .loginConnections .beam{stroke-dasharray:7 130;--offset:7px;--alpha:.65}
        .loginConnections .tip{stroke-width:5;stroke-dasharray:.02 130;--offset:14px;--alpha:1}
        .welcome h1{font-size:2.85rem;font-weight:660;line-height:1.12;letter-spacing:-.03em;text-wrap:balance}
        .signInPanel>p{font-size:1.1rem;margin:.68rem 0 1.9rem}
        .signInActions{width:min(100%,20rem);margin:auto}
        .signInActions button{width:100%;min-height:3.25rem;font-size:1rem;border-radius:.88rem}
        #signin{
          background:linear-gradient(#fff3,transparent 52%,#1c0a551a),var(--brand);
          border-color:#5432be;box-shadow:inset 0 1px 1px #ffffff85,0 2px 0 #4623aa,0 8px 16px -7px #5431bc82;
          gap:.6rem;text-shadow:0 1px 2px #2f156c77;transition:transform var(--speed),filter var(--speed)
        }
        #signin svg{width:1.55rem;height:1.55rem}
        #signin svg g{display:none}
        #signin:active{filter:brightness(.93)}
        #invitation details{margin-top:.8rem;text-align:left}
        #invitation summary{
          display:flex;align-items:center;justify-content:center;gap:.3rem;min-height:2.75rem;list-style:none;
          font-weight:var(--heavy);color:var(--accent);border-radius:var(--small)
        }
        #invitation summary::-webkit-details-marker{display:none}
        #invitation summary svg{width:1rem;height:1rem;transition:transform var(--speed)}
        #invitation details[open] summary{margin-bottom:.3rem}
        #invitation details[open] summary svg{transform:rotate(180deg)}
        #invitation label{gap:.5rem}
        #invitation input{min-height:3rem}
        #app:has(.welcome) + #notice:not(:empty){bottom:calc(1rem + env(safe-area-inset-bottom));text-align:center}
        @media(max-width:46rem){.loginConnections{width:56rem}}
        @media(max-width:35rem){
          .loginConnections{width:155vw;height:70vw;transform:translateY(-.95em)}
          .loginConnections circle{transform:scaleY(.78)}
          .loginConnections .socket{r:10px}
          .loginConnections .socket+circle{r:5px}
          .loginConnections .wire{stroke-width:2}
          .loginConnections .tip{stroke-width:7}
          .welcome h1{font-size:2rem}
          .signInPanel>p{font-size:1rem}
        }
        @media(max-height:35rem){
          .welcome{padding-block:calc(3rem + env(safe-area-inset-top)) calc(1.5rem + env(safe-area-inset-bottom))}
          .loginArt{font-size:.52rem;margin-bottom:1.65em}
          .loginConnections{width:min(155vw,53rem);height:auto;transform:none}
          .loginConnections circle{transform:none}
          .welcome h1{font-size:1.85rem}
          .signInPanel>p{margin:.4rem 0 1rem}
          #invitation details{margin-top:.4rem}
          #app:has(.welcome) + #notice:not(:empty){
            top:calc(.5rem + env(safe-area-inset-top));bottom:auto;padding:.55rem .8rem
          }
        }
        @media(forced-colors:active){.loginConnections{display:none}.loginOwl{forced-color-adjust:none}}
        @media(hover:hover){
          #signin:hover:not(:active){filter:brightness(1.06)}
          #invitation summary:hover{text-decoration:none}
        }
        @media(prefers-reduced-motion:no-preference){
          .loginConnections .pulse use{animation:loginPulse var(--timing) cubic-bezier(.25,0,.5,1) infinite}
          @keyframes loginPulse{
            0%{opacity:0;stroke-dashoffset:calc(16px - var(--offset))}
            9%{opacity:var(--alpha)}
            48%{opacity:var(--alpha);stroke-dashoffset:calc(-94px - var(--offset))}
            54%,100%{opacity:0;stroke-dashoffset:calc(-110px - var(--offset))}
          }
          #signin:active{transform:translateY(2px)}
          #signin svg{transition:transform .42s cubic-bezier(.2,1.3,.35,1)}
          #signin:is(:hover,:focus-visible) svg{transform:scale(1.12)}
          #signin:is(:hover,:focus-visible) svg>path{opacity:.28;transition:opacity .14s}
          #signin:is(:hover,:focus-visible) svg g{display:inline}
          #signin:is(:hover,:focus-visible) svg g path{
            stroke-dasharray:var(--length) 36px;
            animation:traceRidge .62s ease-in-out var(--delay) backwards
          }
          #signin svg g path:nth-child(1){--length:10px;--delay:.08s}
          #signin svg g path:nth-child(2){--length:16px;--delay:.21s}
          #signin svg g path:nth-child(3){--length:26px;--delay:.34s}
          @keyframes traceRidge{from{stroke-dashoffset:calc(var(--length) + 1px)}to{stroke-dashoffset:0}}
          #app:not([inert]) .owlEyes{
            transform-box:fill-box;transform-origin:50% 58%;animation:owlBlink 24s ease-in-out infinite
          }
          @keyframes owlBlink{
            0%,12%,13%,39%,40%,56%,57%,86%,87%,100%{transform:scaleY(1)}
            12.35%,12.5%,39.35%,39.5%,56.35%,56.5%,86.35%,86.5%{transform:scaleY(.12)}
          }
          .loginOwl .lucide-shield-check{transition:transform .32s cubic-bezier(.2,1.3,.35,1)}
          .welcome:has(#signin:is(:hover,:focus-visible)) .lucide-shield-check{transform:translateY(-1.5px)}
          #app[inert] .loginConnections .pulse use{animation-play-state:paused}
        }
        """
}
