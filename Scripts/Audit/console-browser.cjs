// Run from the checkout with the opt-in ConsoleViewTests export. Every request is intercepted.
const { chromium, webkit } = require('playwright-core');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const dir = process.argv[2];
const views = name => JSON.parse(fs.readFileSync(dir + '/' + name + '.json'));
const sample = views('sample');
const problems = [];
async function run(browser) {
  const page = await browser.newPage({ reducedMotion: 'reduce', serviceWorkers: 'block' });
  page.setDefaultTimeout(15000);
  page.on('pageerror', e => problems.push(e.message));
  let visits = 0, scenario = sample, destination, fail = false, acceptSwitch = false, writes = [];
  await page.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin !== 'https://fixture.invalid') return route.abort();
    switch (url.pathname) {
      case '/invitation': return route.fulfill({json:{html:''}});
      case '/view':
        if (fail) return route.abort();
        if (destination === 'Login') return route.fulfill({status:401,json:{}});
        return route.fulfill({json:{html:scenario[destination || route.request().postDataJSON().page],csrf:'fixture'}});
      case '/command':
        if(route.request().postDataJSON().action==='history'){
          const periods=[
            {label:'24 hours',checks:0,ok:0,unknown:3},
            {label:'7 days',checks:80,ok:79,unknown:5,latency:43},
            {label:'30 days',checks:410,ok:384,unknown:19,latency:55}
          ];
          return route.fulfill({json:{message:'Fixture history',periods}});
        }
        writes.push(route.request().postDataJSON());
        if(acceptSwitch && writes.at(-1).action==='switch'){
          scenario=views('switching');
          return route.fulfill({json:{message:'Handover requested.'}});
        }
        return route.fulfill({status:409,json:{error:'Fixture refused'}});
      case '/owl.png': return route.fulfill({path:'Resources/ruru-owl.png'});
      case '/bot.png': return route.fulfill({path:'Resources/ManagementSwiftBot.png'});
      case '/': return route.fulfill({path:dir+'/index.html'});
      case '/console.js':
      case '/console.css': return route.fulfill({path:dir+url.pathname});
      default: return route.abort();
    }
  });
  async function visit(name, fixture = sample) {
    scenario = fixture;
    destination = (process.env.BASELINE || name === 'Login') ? name : null;
    // A unique query ensures this is a new document even when only the fragment changes.
    const hash = destination ? '' : '#' + encodeURIComponent(name);
    await page.goto('https://fixture.invalid/?visit=' + (++visits) + hash);
    await page.waitForSelector(name === 'Login' ? '#signin' : 'main');
    await page.evaluate(async () => {
      await document.fonts.ready;
      await Promise.all([...document.images].map(i => i.decode().catch(()=>{})));
    });
    destination = null;
  }
  const quick = process.env.QUICK;
  const widths = quick ? [1440,375] : [1440,375,430,768,1024,1920];
  for (const theme of ['light','dark']) {
    await page.emulateMedia({ colorScheme:theme });
    async function inspect(name){
      for (const width of widths) {
        await page.setViewportSize({ width, height: width < 600 ? 844 : 960 });
        await page.mouse.move(1,1);
        const focus={Rename:'.rename[open]',Recovery:'.serviceControls details[open]',Slow:'article:has-text("Open latency warning")',Unavailable:'.assessment .grid section:last-child',Maintenance:'form[data-action=planWindow]',Escalation:'[name=grace]',Restricted:'form[data-action=planWindow]',Scheduled:'article:has([data-action=cancelWindow])',Observation:'.history:focus'}[name];
        if(focus)await page.locator(focus).first().evaluate(el=>el.scrollIntoView({block:'center'}));
        if(process.env.AXE && (width===1440 || width===375)){
          if(!await page.evaluate(()=>!!window.axe))await page.addScriptTag({path:require.resolve('axe-core/axe.min.js')});
          const issues=await page.evaluate(async()=> (await axe.run({runOnly:{type:'tag',values:['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa']}})).violations.map(v=>[v.id,v.nodes[0].target,v.nodes[0].failureSummary]));
          if(issues.length)problems.push([theme,name,width,issues]);
        }
        const overflow = await page.evaluate(()=>Math.max(document.documentElement.scrollWidth - innerWidth,
          ...Array.from(document.querySelectorAll('dialog[open],.pathPoint,.signal,.nodePanel,.vital,.bottom button'),el=>el.scrollWidth-el.clientWidth)));
        if (overflow > 1) problems.push([theme,name,width,overflow]);
        const review=['Overview','Services','Activity','Incidents','Monitors','Node','Handover','Availability','Standbys','Readiness','Observation','Recovery','Maintenance','Escalation','Unprotected','Scheduled','Restricted','Empty','Stale','Slow','Large','Unavailable'];
        if (!process.env.CHECK && (width === 1440 || width === 375 || process.env.REVIEW && review.includes(name)))
          // Hiding the caret writes an inline style into the focused form.
          // Keep the DOM intact for the server revision comparison.
          await page.screenshot({caret:'initial',path:dir+'/'+name+'-'+width+'-'+theme+'.png',fullPage:width>600 && !focus && !await page.locator('dialog[open]').count()});
      }
    }
    for (const name of [...Object.keys(sample),'Login']) {
      await visit(name);
      await inspect(name);
    }
    if(!process.env.BASELINE){
      await visit('Users');
      const owner = page.locator('[data-record=rename-owner]');
      await owner.locator('summary').press('Enter');
      await owner.locator('input').fill('Edited owner');
      await inspect('Rename');
      await page.evaluate(()=>refresh(false));
      assert.equal(await owner.locator('input').inputValue(),'Edited owner');
      assert.ok(await owner.locator('button[type=submit]').isEnabled());
      const original = scenario;
      scenario = views('readonly');
      await page.evaluate(()=>refresh(false));
      assert.ok(await owner.locator('button[type=submit]').isDisabled());
      assert.equal(await owner.locator('input').inputValue(),'Edited owner');
      await owner.locator('[data-cancel-rename]').click();
      await page.waitForSelector('.rename',{state:'detached'});
      scenario = original;
      await visit('Overview');
      await page.locator('.serviceCard [data-page=Services]:has-text("SwiftBot")').first().click();
      await page.click('[data-node=backup-mac]');
      await page.waitForSelector('[data-panel=backup-mac]:visible');
      assert.ok(await page.isHidden('#topology'));
      await inspect('Node');
      await page.click('.nodePanel:visible [data-inspect]');
      await page.waitForSelector('#readiness:visible');
      await inspect('Readiness');
      assert.equal(writes.length,0);
      await page.goBack();
      await page.waitForSelector('[data-panel=backup-mac]:visible');
      await page.goBack();
      await page.waitForSelector('#topology:visible');
      await page.goForward();
      await page.waitForSelector('[data-panel=backup-mac]:visible');
      await page.click('[data-return]:visible');
      await page.click('[data-action=switch] button');
      assert.match(await page.locator('dialog').innerText(),/Home Mac[\s\S]*Backup Mac[\s\S]*interrupted/);
      await inspect('Handover');
      await page.evaluate(()=>window.dispatchEvent(new Event('offline')));
      assert.ok(await page.isDisabled('[data-accept]'));
      await page.keyboard.press('Escape');
      assert.equal(writes.length,0);
      await visit('Overview');
      const strip=page.locator('[data-strip]').first();
      await strip.hover();
      assert.ok(await page.locator('.reading:visible').count());
      await strip.click({position:{x:3,y:8}});
      assert.equal(await strip.getAttribute('aria-valuenow'),'1');
      await strip.focus();
      await page.keyboard.press('Home');
      assert.equal(await strip.getAttribute('aria-valuenow'),'1');
      await page.keyboard.press('End');
      assert.equal(await strip.getAttribute('aria-valuenow'),await strip.getAttribute('aria-valuemax'));
      await strip.scrollIntoViewIfNeeded();
      await inspect('Observation');
      await page.locator('.signal [data-page=Monitors][data-ref]').first().click();
      await page.waitForSelector('article details[open]');
      await page.locator('article:has(details[open]) [data-action=history] button').first().click();
      await page.waitForSelector('dialog .coverage');
      const report=await page.locator('dialog').innerText();
      assert.match(report,/0 passed · 0 failed · 3 unknown/);
      assert.match(report,/79 passed · 1 failed · 5 unknown/);
      assert.match(report,/cannot establish uptime/i);
      assert.doesNotMatch(report,/98.75%/);
      const ratio=await page.locator('.coverage').nth(1).evaluate(el=>el.querySelector('.passed').getBoundingClientRect().width/el.getBoundingClientRect().width);
      assert.ok(Math.abs(ratio-79/85)<0.001);
      await inspect('Availability');
      await page.keyboard.press('Escape');
      await visit('Services',views('manyReady'));
      await inspect('Standbys');
      await visit('Services',views('healthy'));
      await page.getByText('Recovery history',{exact:true}).click();
      await page.locator('.serviceControls details[open]').scrollIntoViewIfNeeded();
      await inspect('Recovery');
      await visit('Overview',views('standbyIssue'));
      await page.locator('.comparison button[data-inspect]').click();
      await page.waitForSelector('#readiness:visible');
      assert.match(await page.locator('#readiness').innerText(),/Not ready/);
      await inspect('Unprotected');
      await inspect('Unavailable');
      await page.evaluate(()=>window.dispatchEvent(new Event('offline')));
      await page.waitForSelector('#readiness .outdated:visible');
      assert.ok(await page.isHidden('#readiness .grid'));
      await inspect('Stale');
      await visit('Monitors',views('empty'));
      await inspect('Empty');
      await visit('Monitors');
      const plan=page.locator('form[data-action=planWindow]').first();
      await page.getByText('Plan maintenance',{exact:true}).first().click();
      await plan.scrollIntoViewIfNeeded();
      await inspect('Maintenance');
      await plan.locator('button').click();
      await page.waitForSelector('#box[open]');
      await page.keyboard.press('Escape');
      assert.equal(writes.length,0);
      await visit('Notifications');
      const rule=page.locator('details:has([name=grace])').first();
      await rule.locator('summary').click();
      await rule.locator('input[name=escalate]').scrollIntoViewIfNeeded();
      await inspect('Escalation');
      await visit('Monitors',views('restricted'));
      await page.getByText('Plan maintenance',{exact:true}).first().click();
      const disabled=page.locator('form[data-action=planWindow] button').first();
      await disabled.scrollIntoViewIfNeeded();
      assert.ok(await disabled.isDisabled());
      await inspect('Restricted');
      await visit('Overview',views('large'));
      await inspect('Large');
      {
        await visit('Monitors',views('slow'));
        assert.match(await page.locator('article:has-text("Open latency warning")').innerText(),/810 ms/);
        await inspect('Slow');
        await visit('Monitors',views('scheduled'));
        const cancel=page.locator('[data-action=cancelWindow] button');
        await cancel.scrollIntoViewIfNeeded();
        await inspect('Scheduled');
        await cancel.click();
        await page.waitForSelector('dialog[open]');
        await page.keyboard.press('Escape');
        assert.equal(writes.length,0);
      }
    }
  }
  if (!process.env.BASELINE) {
    await page.setViewportSize({width:375,height:844});
    await visit('Overview');
    assert.equal(await page.locator('header .access').count(),0);
    assert.equal(await page.getByRole('button',{name:/Incidents.*2 open incidents/}).count(),1);
    const sizes=await page.locator('.serviceCard .serviceIcon').evaluateAll(icons=>
      icons.map(el=>[el.offsetWidth, el.offsetHeight]));
    assert.ok(sizes.length>1 && sizes.every(([w,h])=>w>0 && w===h && w===sizes[0][0]));
    await page.keyboard.press('Tab');
    assert.ok(await page.locator('.skip:focus-visible').count());
    await page.click('.bottom [data-page=Monitors]');
    await page.fill('#filter','router');
    assert.equal(await page.locator('article:visible').count(),1);
    await page.fill('#filter','');
    await page.selectOption('[name=category]','Down');
    assert.equal(await page.locator('article:visible').count(),2);
    await page.selectOption('[name=category]','All');
    await page.selectOption('[name=sort]','name');
    assert.equal(await page.locator('article h3').first().innerText(),'Backup server');
    await page.getByText('Recent results',{exact:true}).first().click();
    await page.getByText('Add check',{exact:true}).click();
    await page.fill('[data-action=monitor] [name=name]','Test WAN');
    await page.evaluate(()=>refresh(false));
    assert.equal(await page.inputValue('[data-action=monitor] [name=name]'),'Test WAN');
    assert.equal(await page.isDisabled('[data-action=monitor] button.primary'),false);
    await page.click('[data-action=monitor] button.primary');
    await page.waitForSelector('.formError');
    assert.equal(writes.length,1);
    // A Mac policy change must invalidate an open draft without losing the user's text.
    scenario=views('readonly');
    await page.evaluate(()=>refresh(false));
    assert.equal(await page.inputValue('[data-action=monitor] [name=name]'),'Test WAN');
    assert.ok(await page.isDisabled('[data-action=monitor] button.primary'));
    assert.equal(writes.length,1);
    await visit('Incidents');
    await page.selectOption('[name=category]','Recovered');
    assert.equal(await page.locator('[data-category=Open]:visible').count(),0);
    assert.equal(await page.locator('[data-category=Recovered]:visible').count(),1);
    await page.selectOption('[name=category]','Open');
    await page.click('summary');
    await page.waitForSelector('[data-category=Open] .event');
    await visit('Activity');
    await page.selectOption('[name=category]','Ownership');
    assert.equal(await page.locator('[data-category=Alerts]:visible').count(),0);
    await page.locator('.record:visible summary').first().click();
    assert.match(await page.locator('.record[open]>small').innerText(),/Ownership #\d+ · Acquired/);
    await page.click('#content [data-page="Audit Log"]');
    // Activity and Audit Log both have a filter. Wait for the authenticated
    // route transition before typing so slow local builds cannot edit Activity.
    await page.getByRole('heading',{name:'Audit Log',exact:true}).waitFor();
    await page.fill('#filter','missing');
    await page.waitForSelector('#noResults');
    await visit('Choose');
    await page.fill('#filter','swiftbot');
    assert.equal(await page.locator('.serviceCard:visible').count(),1);
    await page.click('.serviceCard:visible [data-page=Services]');
    await page.waitForSelector('[data-action=stop]');
    assert.equal(await page.locator('.bottom [aria-current]').innerText(),'Services');
    await page.click('[data-action=stop] button');
    assert.equal(await page.evaluate(()=>document.activeElement.textContent),'Cancel');
    await page.keyboard.press('Escape');
    assert.equal(writes.length,1);
    await page.click('[data-action=switch] button');
    await page.click('dialog .primary');
    await page.waitForSelector('.formError');
    assert.equal(writes.length,2);
    assert.equal(writes[1].fields.node,'backup-mac');
    await page.click('[data-action=switch] button');
    scenario=views('standbyIssue');
    await page.evaluate(()=>refresh(false));
    assert.ok(await page.isDisabled('[data-accept]'));
    await page.keyboard.press('Escape');
    assert.equal(writes.length,2);
    scenario=sample;
    await page.click('#refresh');
    await page.click('[data-action=switch] button');
    acceptSwitch=true;
    await page.click('dialog .primary');
    await page.getByText('Waiting for the prior grant to end',{exact:true}).waitFor();
    assert.equal(await page.locator('[data-action=switch]').count(),0);
    assert.equal(writes.length,3);
    acceptSwitch=false;
    scenario=sample;
    fail=true;
    await page.click('#refresh');
    await page.waitForSelector('#app.old');
    assert.ok(await page.isDisabled('[data-action=stop] button'));
    fail=false;
    await page.click('#refresh');
    await page.waitForSelector('#app:not(.old) [data-action=stop] button:enabled');
    fail=true;
    await page.goto('https://fixture.invalid/');
    await page.waitForSelector('.loading #refresh');
    fail=false;
    await page.click('#refresh');
    await page.waitForSelector('#content');
    await page.evaluate(()=>window.dispatchEvent(new Event('offline')));
    await page.waitForSelector('.overviewTitle .outdated:visible');
    assert.ok(await page.locator('.overviewTitle h2').isHidden());
    await page.click('#refresh');
    await page.waitForSelector('.overviewTitle h2:visible');
    await visit('Services',views('readonly'));
    assert.equal(await page.locator('header .access').innerText(),'Read only');
    assert.ok(await page.isDisabled('[data-action=stop] button'));
    await visit('Users',views('restricted'));
    assert.equal(await page.locator('.rename,[data-action=adminRename]').count(),0);
    assert.equal(await page.locator('[data-action=adminInvite]').count(),0);
    assert.equal(await page.locator('header .access').innerText(),'One service');
    await page.click('header .access');
    await page.waitForSelector('#content h1:text-is("Remote Access")');
    await visit('Overview',views('empty'));
    assert.equal(await page.locator('.incidentCount').count(),0);
    assert.equal(await page.locator('.signal').count(),0);
    await visit('Overview',views('partial'));
    assert.equal(await page.locator('.signal .Unknown').count(),1);
    assert.equal(await page.locator('.signal .Passed').count(),1);
    await visit('Services',views('authority'));
    assert.equal(await page.locator('#connection').innerText(),'Management connected');
    assert.doesNotMatch(await page.locator('#topology .states').innerText(),/Protected/);
    await visit('Services',views('standbyIssue'));
    assert.equal(await page.locator('[data-action=switch]').count(),0);
    await visit('Services',views('ownerIssue'));
    await page.waitForSelector('.foot .warningText:visible');
    await visit('Services',views('multiple'));
    for (const [width,height] of [[375,844],[768,1024],[844,390],[1024,768]]) {
      await page.setViewportSize({width,height});
      await page.evaluate(()=>document.documentElement.style.fontSize='150%');
      assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
    }
    await visit('Overview',views('large'));
    assert.equal(await page.locator('.signal').count(),6);
    await page.locator('.facts [data-page=Monitors]').click();
    await page.waitForSelector('article');
    assert.equal(await page.locator('article').count(),48);
    await page.fill('#filter','Endpoint 40');
    assert.equal(await page.locator('article:visible').count(),1);
    await visit('Services',views('expiring'));
    await page.waitForSelector('#app.past');
    assert.equal(await page.locator('.states:visible').count(),0);
    if(!process.env.CHECK) {
      for(const [name,fixture] of [['Overview','single'],['Overview','empty'],['Services','multiple'],['Services','readonly'],['Services','switching'],['Internet','delayed']]){
        await page.setViewportSize({width:768,height:1024});
        await visit(name,views(fixture));
        await page.screenshot({path:dir+'/'+fixture+'-tablet.png',fullPage:true});
      }
    }
    const colorScheme = () => page.evaluate(()=>getComputedStyle(document.documentElement).colorScheme);
    await page.emulateMedia({colorScheme:'dark'});
    await visit('Settings');
    await page.selectOption('#appearance','light');
    assert.equal(await colorScheme(),'light');
    await visit('Login');
    assert.equal(await page.locator('#appearance').count(),0);
    assert.equal(await colorScheme(),'dark');
    await page.emulateMedia({colorScheme:'light'});
    assert.equal(await colorScheme(),'light');
    await page.emulateMedia({colorScheme:'dark'});
    assert.equal(await colorScheme(),'dark');
    assert.equal(await page.locator('#register').count(),0);
    const signIn = page.getByRole('button',{name:'Sign in with passkey'});
    assert.equal(await page.locator('.welcome details').count(),0);
    const loginMotion = () => page.locator('.loginConnections').evaluate(art => art.getAnimations({subtree:true}).length);
    const blinking = () => page.locator('.owlEyes').evaluate(eyes =>
      eyes.getAnimations().some(a => a.animationName === 'owlBlink'));
    const fingerprintMotion = () => signIn.locator('svg').evaluate(icon => icon.getAnimations({subtree:true})
      .filter(a => a.animationName === 'traceRidge').map(a => a.effect.getTiming().iterations));
    await signIn.hover();
    assert.equal(await loginMotion(),0);
    assert.equal(await blinking(),false);
    assert.deepEqual(await fingerprintMotion(),[]);
    await page.mouse.move(1,1);
    await page.emulateMedia({reducedMotion:'no-preference'});
    assert.ok(await loginMotion() > 0);
    assert.equal(await blinking(),true);
    assert.deepEqual(await fingerprintMotion(),[]);
    await signIn.hover();
    assert.deepEqual(await fingerprintMotion(),[1,1,1]);
    await page.mouse.move(1,1);
    assert.deepEqual(await fingerprintMotion(),[]);
    await signIn.hover();
    assert.deepEqual(await fingerprintMotion(),[1,1,1]);
    await page.emulateMedia({reducedMotion:'reduce'});
    assert.equal(await loginMotion(),0);
    assert.equal(await blinking(),false);
    assert.deepEqual(await fingerprintMotion(),[]);
    for (const [width,height] of [[320,568],[740,360],[568,320]]) {
      await page.setViewportSize({width,height});
      const bounds = await signIn.boundingBox();
      assert.ok(bounds && bounds.y >= 0 && bounds.y + bounds.height <= height);
      const bird = await page.locator('.loginOwl').boundingBox();
      const shield = await page.locator('.loginOwl .lucide-shield-check').boundingBox();
      assert.ok(bird && shield && shield.x > bird.x + bird.width / 2 && shield.y + shield.height < bounds.y);
      assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth <= innerWidth));
    }
    await page.route('**/login',route=>route.fulfill({status:429,json:{error:'Please wait a minute before trying again.'}}));
    await signIn.press('Enter');
    await page.getByRole('status').filter({hasText:'Please wait a minute'}).waitFor();
    const notice = await page.locator('#notice').boundingBox();
    const owl = await page.locator('.loginOwl').boundingBox();
    assert.ok(notice && owl && notice.y + notice.height <= owl.y);
    assert.ok(await signIn.evaluate(button=>button===document.activeElement));
    await visit('Settings');
    assert.equal(await page.inputValue('#appearance'),'light');
    assert.equal(await colorScheme(),'light');
    console.log('Interactions passed');
  }
  console.log('Checked', widths, JSON.stringify(problems));
  assert.deepEqual(problems, []);
}
(async()=>{
  const browser = process.env.WEBKIT ? await webkit.launch() : await chromium.launch({channel:'chromium'});
  try { await run(browser); } finally { await browser.close(); }
})().catch(e=>{console.error(e);process.exitCode=1});
