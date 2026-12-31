// Browser audit of the actual Swift console shell, script, styles, and rendered fixtures.
// Synthetic view responses only. No listener, site credentials, passkeys or remote assets.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { chromium, webkit } = require('playwright-core');
const [source, out] = process.argv.slice(2);
assert.ok(source && out, 'Usage: node Scripts/Audit/console-adaptive.cjs EXPORTED_VIEWS OUTPUT');
fs.mkdirSync(out, { recursive: true });
const root = 'https://fixture.invalid';
const engine = process.env.WEBKIT ? 'webkit' : 'chromium';
const read = name => fs.readFileSync(path.join(source, name));
const load = name => JSON.parse(read(name + '.json'));
const ref = (page, id) => crypto.createHash('sha256').update(page + '/' + id).digest('hex').slice(0, 32);
const dimensions = process.env.QUICK ? [[1440,900],[375,812]] : [[1920,1080], [1440,900], [1280,800], [1024,768], [820,1180], [1180,820], [430,932], [375,812]];
const assets = Object.fromEntries(['index.html','console.js','console.css'].map(name => [name, read(name).length]));
const selected = process.env.SCENARIO?.split(',');
const manifest = process.env.BASELINE ? [] : load('adaptive');
const issues = [];
const checks = [];
const axeRules = ['wcag2a','wcag2aa','wcag21a','wcag21aa','wcag22aa'];
function fixture(entry) {
  const name = 'adaptive-' + entry.scenario;
  const pages = load(name);
  // Follow the server's raw selection on in-app navigation and its opaque reference on reload.
  const view = ({page, service}) => {
    if (service && ['Services','Activity'].includes(page)) {
      const id = entry.services.find(id => service === id || service === '@'+ref('Services',id));
      return id && pages[page+'/'+id];
    }
    return pages[page];
  };
  return (page, id, suffix='') => {
    const hash = '#'+page + (id ? '/'+ref('Services',id) : '');
    return {name:name+'-'+page+suffix, hash, html:view({page,service:id}), view, entry, page, id};
  };
}

const samples = [];
const timings = [];
const comparison = [
  ['sample','Users'], ['sample','Overview'], ['sample','Services'], ['readonly','Services'],
  ['healthy','Overview'], ['empty','Overview'], ['ownerIssue','Services']
];
function addProblem(name, detail) {
  issues.push({ name, detail });
  console.error(name, JSON.stringify(detail));
}
// axe cannot always resolve the overlapping wordmark or translucent navigation.
// Test text on the declared solid surfaces. For the floating bar composite its
// background on both black and white, taking the worse ratio for each label.
function navigationContrast() {
  const canvas = document.createElement('canvas');
  canvas.width = canvas.height = 1;
  const ctx = canvas.getContext('2d', {willReadFrequently:true});
  function luminance(layers) {
    for (const color of layers) {
      ctx.fillStyle = color;
      ctx.fillRect(0,0,1,1);
    }
    const linear = [...ctx.getImageData(0,0,1,1).data].slice(0,3).map(channel=>{
      const c = channel / 255;
      return c <= .04045 ? c/12.92 : ((c+.055)/1.055)**2.4;
    });
    return .2126*linear[0]+.7152*linear[1]+.0722*linear[2];
  }
  return [...document.querySelectorAll('aside .brand span,nav button>span')].filter(el=>el.getClientRects().length)
    .map(el=>{
      const backgrounds = [];
      const rail = el.closest('.bottom,aside');
      for (let node=el; node; node=node.parentElement) {
        backgrounds.unshift(getComputedStyle(node).backgroundColor);
        if (node===rail) break;
      }
      const ink = luminance([getComputedStyle(el).color]);
      const ratio = Math.min(...['black','white'].map(base=>{
        const bg = luminance([base,...backgrounds]);
        return (Math.max(bg,ink)+.05)/(Math.min(bg,ink)+.05);
      }));
      const role = el.className || el.closest('button')?.dataset.page || 'wordmark';
      return [role,Number(ratio.toFixed(3))];
    });
}
async function audit(browser) {
  const context = await browser.newContext({ serviceWorkers:'block', reducedMotion:'reduce', deviceScaleFactor:1 });
  const page = await context.newPage();
  page.setDefaultTimeout(8000);
  let current, label, visit = 0;
  page.on('pageerror', error => addProblem(label, error.message));
  await context.route('**/*', route => {
    const request = route.request();
    const url = new URL(request.url());
    if (url.origin !== root) {
      addProblem(label, 'External request blocked: ' + url.origin);
      return route.abort();
    }
    switch (url.pathname) {
      case '/': return route.fulfill({ path:path.join(source, 'index.html') });
      case '/console.js':
      case '/console.css': return route.fulfill({ path:path.join(source, url.pathname.slice(1)) });
      case '/bot.png': return route.fulfill({ path:'Resources/ManagementSwiftBot.png' });
      case '/owl.png': return route.fulfill({ path:'Resources/ruru-owl.png' });
      case '/view': {
        const html = current.view(request.postDataJSON());
        if (html) return route.fulfill({ json:{ html, csrf:'fixture' } });
        break;
      }
      case '/favicon.ico': return route.fulfill({ status:204 });
    }
    addProblem(label, 'Unexpected request: ' + url.pathname);
    return route.abort();
  });

  async function open(spec, theme) {
    current = spec;
    label = spec.name + '-' + theme;
    await page.emulateMedia({ colorScheme: theme });
    // Changing just a fragment could preserve a prior document and its timers.
    await page.goto(root + '/?fixture=' + (++visit) + (spec.hash || ''));
    await page.locator('#content').waitFor();
    await page.waitForFunction(() => document.fonts.status === 'loaded' &&
      [...document.images].every(image => image.complete && image.naturalWidth > 0));
    if (spec.entry) {
      assert.equal(new URL(page.url()).hash, spec.hash, label);
      if (spec.id) {
        const name = spec.entry.names[spec.entry.services.indexOf(spec.id)];
        assert.ok((await page.locator('#topology h1').innerText()).includes(name), label);
        assert.equal(await page.locator('#topology .vital').count(),3,label);
        if (spec.entry.scenario === 'readOnly') {
          assert.equal(await page.locator('#topology form[data-action] button:enabled').count(),0,label);
        }
      } else if (spec.page === 'Overview') {
        const count = spec.entry.services.length;
        assert.equal(await page.locator('.comparison .serviceCard').count(), Math.min(5,count), label);
        assert.equal(await page.locator('.setupGuide').count(), count || spec.entry.monitors.length ? 0 : 1, label);
        if (spec.entry.scenario === 'degraded') {
          assert.ok(await page.locator('.attention .issue').first().evaluate(el => el.classList.contains('bad')), label);
        }
      }
    }
  }
  async function capture(spec, theme) {
    await open(spec, theme);
    for (const [width, height] of dimensions) {
      label = spec.name + '-' + width + 'x' + height + '-' + theme;
      await page.setViewportSize({ width, height });
      await page.evaluate(() => window.scrollTo(0,0));
      if ((spec.compare || spec.entry?.scenario === 'maximum') && width === 1440 && theme === 'dark') {
        // Force real re-render, style and layout. This includes the local Playwright route turn.
        const refreshMS = await page.evaluate(async () => {
          const values = [];
          for (let i=0;i<11;i++) {
            const start = performance.now();
            await refresh(true);
            void document.body.offsetHeight;
            if (i) values.push(performance.now()-start);
          }
          return values;
        });
        refreshMS.sort((a,b) => a-b);
        timings.push({ name:spec.name, medianMS:(refreshMS[4]+refreshMS[5])/2, maxMS:refreshMS.at(-1), refreshMS });
      }
      const metrics = await page.evaluate(() => {
        const clipping = [...document.querySelectorAll(
          '.person,.rename form,.picker,#serviceMenu,.serviceCard,.serviceCard .resource,.overviewTitle,.facts,.indicator,.signal,.signal .resource,.vital,.pathPoint,.serviceAlert,.moment,.moment time,.issue,.badge,#topology h1'
        )].filter(el => el.clientWidth > 0 && el.scrollWidth - el.clientWidth > 1)
          .map(el => [el.className || el.tagName,el.scrollWidth - el.clientWidth]);
        for (const clock of document.querySelectorAll('.moment time')) {
          if (!clock.clientWidth) continue;
          const stamp = document.createRange();
          stamp.selectNodeContents(clock.firstChild);
          if (stamp.getClientRects().length > 1 ||
              stamp.getBoundingClientRect().right >= clock.nextElementSibling.getBoundingClientRect().left) {
            clipping.push(['Timeline clock wraps or overlaps its marker',clock.textContent]);
          }
        }
        return {
          overflow: document.documentElement.scrollWidth - innerWidth, clipping,
          documentHeight: document.documentElement.scrollHeight,
          elements: document.querySelectorAll('*').length,
          current: !!document.querySelector('#content') && !document.querySelector('#app.old')
        };
      });
      const htmlBytes = Buffer.byteLength(spec.html);
      samples.push({ name:label, width, height, theme, htmlBytes, ...metrics });
      if (!metrics.current) addProblem(label, 'View is missing or stale');
      if (metrics.overflow > 1) addProblem(label, 'Document overflow ' + metrics.overflow + 'px');
      if (metrics.clipping.length) addProblem(label, metrics.clipping);
      const keyWidth = width === 1440 || width === 375;
      if (!process.env.CHECK) {
        await page.screenshot({ path:path.join(out, label+'.png'), animations:'disabled' });
        if (process.env.FULL && keyWidth && metrics.documentHeight > height) {
          await page.screenshot({ path:path.join(out, label+'-full.png'), animations:'disabled', fullPage:true });
        }
      }
      if (process.env.AXE && keyWidth) {
        if (!await page.evaluate(() => !!window.axe)) {
          await page.addScriptTag({path:require.resolve('axe-core/axe.min.js')});
        }
        const results = await page.evaluate(async tags => {
          const report = await axe.run({ runOnly:{type:'tag',values:tags} });
          return {
            passes:report.passes.length, incomplete:report.incomplete.map(rule=>rule.id),
            manual:report.incomplete.map(rule=>[rule.id,rule.nodes[0]?.target,rule.nodes[0]?.failureSummary]),
            violations:report.violations.map(rule=>[rule.id,rule.nodes[0].target,rule.nodes[0].failureSummary])
          };
        }, axeRules);
        const navigation = await page.evaluate(navigationContrast);
        const low = navigation.filter(([,ratio])=>ratio<4.5);
        if (low.length) addProblem(label, ['Navigation contrast',low]);
        checks.push({name:label,...results,navigation});
        if (results.violations.length) addProblem(label, results.violations);
      }
      if (spec.entry && keyWidth) {
        const textOverflow = await page.evaluate(() => {
          document.documentElement.style.fontSize='150%';
          const overflow = document.documentElement.scrollWidth - innerWidth;
          document.documentElement.style.removeProperty('font-size');
          return overflow;
        });
        if (textOverflow > 1) addProblem(label, 'Overflow with 150% text: '+textOverflow+'px');
      }
    }
  }
  if (!selected) for (const [scenario, pageName] of comparison) {
    const html = load(scenario)[pageName];
    const spec = { name:scenario+'-'+pageName, html, compare:true, view: () => html };
    for (const theme of ['dark','light']) await capture(spec, theme);
  }
  if (!process.env.BASELINE) {
    assert.equal(manifest.length, 20);
    if (selected) for (const name of selected) assert.ok(manifest.some(x=>x.scenario===name),name);
    for (const entry of manifest) {
      if (selected && !selected.includes(entry.scenario)) continue;
      const spec = fixture(entry);
      const captures = [spec('Overview')];
      if (entry.services.length) captures.push(spec('Services',entry.services[0]));
      if (entry.scenario === 'fleet' || entry.scenario === 'longNames') {
        entry.services.slice(1).forEach((id,i)=>captures.push(spec('Services',id,'-'+(i+2))));
      }
      if (['monitoring','cellular','maintenance','maximum'].includes(entry.scenario)) captures.push(spec('Monitors'));
      if (['degraded','correlated','recovered'].includes(entry.scenario)) captures.push(spec('Incidents'));
      if (entry.scenario === 'degraded') captures.push(spec('Activity'));
      for (const view of captures) for (const theme of ['dark','light']) await capture(view, theme);
      console.log('Checked', entry.scenario, captures.map(x=>x.name).join(' '));
    }
    if (!selected || selected.includes('degraded')) {
      const entry = manifest.find(x=>x.scenario==='degraded');
      await page.setViewportSize({width:375,height:812});
      for (const [destination, id] of [
        ['Services', entry.services[1]], ['Incidents', entry.incidents[0]], ['Monitors', entry.monitors[0]]
      ]) {
        label = 'Navigation to ' + destination;
        await open(fixture(entry)('Overview'), 'light');
        const token = ref(destination,id);
        const link = page.locator('[data-page="'+destination+'"][data-ref="'+token+'"]').first();
        await link.focus();
        await page.keyboard.press('Enter');
        const target = destination === 'Services' ? '#topology' : '[data-anchor="'+token+'"]';
        await page.locator(target).waitFor();
        assert.equal(new URL(page.url()).hash,'#'+destination+'/'+token);
        if (destination !== 'Services') assert.ok(await page.locator(target+':focus').count(), label);
        await page.goBack();
        await page.locator('.overviewTitle').waitFor();
        assert.equal(new URL(page.url()).hash,'#Overview');
        await page.goForward();
        await page.locator(target).waitFor();
        await page.reload();
        await page.locator(target).waitFor();
        if (destination === 'Services') {
          assert.ok((await page.locator('#topology h1').innerText()).includes(entry.names[1]));
        } else if (destination === 'Monitors') {
          assert.ok(await page.locator(target+' [data-results][open]').count());
        }
      }
      await open(fixture(entry)('Services',entry.services[0]), 'light');
      const picker = page.locator('#servicePicker');
      const choices = page.locator('#serviceMenu');
      const next = choices.locator('[data-ref="'+ref('Services',entry.services[1])+'"]');
      await picker.press('Enter');
      await next.focus();
      await page.evaluate(() => refresh(true));
      assert.ok(await next.evaluate(el=>document.activeElement===el));
      await page.keyboard.press('Escape');
      assert.ok(await choices.isHidden());
      assert.ok(await picker.evaluate(el=>document.activeElement===el));
      await picker.press('Enter');
      await next.press('Enter');
      await picker.filter({hasText:entry.names[1]}).waitFor();
      await page.goBack();
      await picker.filter({hasText:entry.names[0]}).waitFor();
      console.log('Service switcher, keyboard focus, history and direct reload passed for services, incidents and monitors');
    }
    if (!selected || selected.includes('swiftBot')) {
      const entry = manifest.find(x=>x.scenario==='swiftBot');
      await open(fixture(entry)('Services',entry.services[0]), 'dark');
      await page.locator('.serviceAlert [data-reveal=application]').click();
      await page.locator('#application[open]').waitFor();
      assert.match(await page.locator('#application').innerText(),/Discord gateway/);
      await page.locator('.vital[data-reveal=leaseFacts]').click();
      await page.locator('#leaseFacts[open]').waitFor();
      await page.selectOption('#range','hour');
      await page.locator('.moment:visible summary').first().click();
      const record = await page.locator('.moment[open]').getAttribute('data-record');
      await page.evaluate(() => refresh(true));
      assert.equal(await page.inputValue('#range'),'hour');
      assert.equal(await page.locator('.moment[open]').getAttribute('data-record'),record);
      assert.equal(await page.locator('#application[open],#leaseFacts[open]').count(),2);
      await page.locator('.feedFoot [data-page=Activity]').click();
      await page.getByText('Clear service',{exact:true}).waitFor();
      await page.goBack();
      await page.locator('.moment[open]').waitFor();
      assert.equal(await page.inputValue('#range'),'hour');
      await page.evaluate(() => window.dispatchEvent(new Event('offline')));
      await page.locator('.vital .outdated:visible').first().waitFor();
      assert.equal(await page.locator('.vital b:visible,.serviceAlert:visible').count(),0);
      assert.ok(await page.locator('[data-action=stop] button').isDisabled());
      console.log('Service evidence disclosures, timeline context and stale guards passed');
    }
  }
  await context.close();
}
(async () => {
  const browser = await (engine === 'webkit' ? webkit : chromium).launch(engine === 'chromium' ? {channel:'chromium'} : {});
  try {
    await audit(browser);
  } finally {
    const record = { engine, version:browser.version(), assets, timings, samples, checks, issues };
    fs.writeFileSync(path.join(out, engine+'.json'), JSON.stringify(record, null, 2));
    await browser.close();
  }
  console.log(engine, 'samples', samples.length, 'assets', assets, 'issues', issues.length);
  assert.deepEqual(issues, []);
})().catch(error => { console.error(error); process.exitCode=1 });
