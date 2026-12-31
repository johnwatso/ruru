// Pair ONLY with ManagementTests.testBrowserFixture in a newly created scratch directory.
const fs = require('node:fs');
const { chromium } = require('playwright-core');
const { setTimeout: wait } = require('node:timers/promises');
const assert = require('node:assert/strict');

async function rehearsal(folder) {
  assert.ok(folder && fs.statSync(folder).isDirectory());
  for (let i=0; i<180 && !fs.existsSync(folder+'/ready'); i++) await wait(500);
  const [port, code] = fs.readFileSync(folder+'/ready','utf8').split('\n');
  assert.match(port, /^\d+$/);
  const browser = await chromium.launch({channel:'chromium'});
  try {
    const context = await browser.newContext({viewport:{width:375,height:844}});
    const page = await context.newPage();
    page.setDefaultTimeout(8000);
    const cdp = await context.newCDPSession(page);
    await cdp.send('WebAuthn.enable');
    await cdp.send('WebAuthn.addVirtualAuthenticator',{options:{
      protocol:'ctap2',transport:'internal',hasResidentKey:true,hasUserVerification:true,
      isUserVerified:true,automaticPresenceSimulation:true
    }});
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    const origin = 'http://localhost:'+port;
    await page.route('**/*',r=>new URL(r.request().url()).origin===origin?r.continue():r.abort());
    await page.goto(origin);
    await page.click('#invitation summary');
    await page.fill('#token',code);
    await page.click('#register');
    await page.getByText(/Passkey created/).waitFor();
    assert.equal(await page.locator('#register').count(),0);
    await page.waitForSelector('#signin:focus');
    await page.keyboard.press('Enter');
    await page.click('.bottom [data-page=More]');
    await page.click('.more [data-page=Users]');
    const editor=page.locator('.person').filter({has:page.locator('[data-target=owner]')});
    await editor.locator('summary').click();
    await editor.locator('input').fill('Discard me');
    await editor.locator('[data-cancel-rename]').click();
    await editor.locator('summary').click();
    assert.equal(await editor.locator('input').inputValue(),'Owner');
    await editor.locator('input').fill('Taylor');
    await editor.locator('button[type=submit]').click();
    const renamedOwner = editor.locator('.row').getByText('Taylor',{exact:true});
    await renamedOwner.waitFor();
    await page.reload();
    await renamedOwner.waitFor();
    assert.equal(await page.locator('.profile').textContent().then(t=>t.includes('Taylor')),true);
    console.log('Owner rename, cancellation, passkey step-up and reload passed');
    await page.click('.bottom [data-page=Services]');
    await page.waitForSelector('[data-action=stop]');
    await page.locator('#topology .states').getByText('Protected',{exact:true}).waitFor();
    await page.click('#topology [data-inspect]');
    await page.waitForSelector('#readiness .grid:visible');
    await page.click('#readiness [data-return]');
    await page.waitForSelector('#topology:visible');
    console.log('Enrolment, login, service evidence and readiness inspection passed');
    await context.setOffline(true);
    await page.waitForSelector('#app.past');
    await wait(16000);
    assert.equal(await page.locator('#topology .states').getByText('Protected',{exact:true}).isVisible(),false);
    assert.ok(await page.isDisabled('[data-action=stop] button'));
    await context.setOffline(false);
    await page.click('#refresh');
    await page.waitForSelector('#app:not(.past) [data-action=stop] button:enabled');
    await page.click('[data-action=stop] button');
    await page.click('dialog .danger');
    await page.locator('#topology .states').getByText('Stopping',{exact:true}).waitFor();
    console.log('Disconnect, recovery, step-up and Stop passed');
    await page.click('.bottom [data-page=More]');
    await page.click('.more [data-page=Settings]');
    await page.click('#content [data-page=Storage]');
    const download = page.waitForEvent('download');
    await page.click('[data-action=backup] button');
    const backup = await download;
    assert.equal(backup.suggestedFilename(),'Ruru-test.json');
    await backup.delete();
    await page.click('.bottom [data-page=More]');
    await page.click('#content [data-action=logout] button');
    await page.waitForSelector('#signin');
    assert.equal(await page.locator('#register').count(),0);
    assert.deepEqual(errors,[]);
    fs.writeFileSync(folder+'/done','');
    console.log('Backup and sign-out passed');
  } finally {await browser.close()}
}
rehearsal(process.argv[2]).catch(e=>{console.error(e);process.exitCode=1});
