'use strict';

const root = document.documentElement;
const theme = document.querySelector('.theme-toggle');
const systemTheme = matchMedia('(prefers-color-scheme: dark)');
const dark = () => root.dataset.theme ? root.dataset.theme === 'dark' : systemTheme.matches;
function webPreview(name) {
  const files = dark()
    ? { desktop: 'Ruru-desktop-dark.png', phone: 'Ruru-phone.png' }
    : { desktop: 'Ruru-desktop.png', phone: 'Ruru-phone-light.png' };
  return files[name];
}
function updateTheme() {
  const hero = document.querySelector('.window');
  hero.querySelector('source').srcset = 'assets/' + webPreview('phone');
  hero.href = hero.querySelector('img').src = 'assets/' + webPreview('desktop');
  theme.setAttribute('aria-label', dark() ? 'Use light mode' : 'Use dark mode');
  updateScreen();
}
theme.hidden = false;
theme.addEventListener('click', () => {
  root.dataset.theme = dark() ? 'light' : 'dark';
  try { localStorage.setItem('theme', root.dataset.theme); } catch {}
  updateTheme();
});
systemTheme.addEventListener('change', updateTheme);

const menu = document.querySelector('.menu');
menu.hidden = false;
menu.addEventListener('click', () => {
  const opening = menu.getAttribute('aria-expanded') !== 'true';
  menu.setAttribute('aria-expanded', String(opening));
  if (opening) document.querySelector('#navigation a').focus({ preventScroll: true });
});
function closeMenu() { menu.setAttribute('aria-expanded', 'false'); }
document.addEventListener('click', event => {
  if (!menu.contains(event.target)) closeMenu();
});
document.addEventListener('focusin', event => {
  if (!event.target.closest('header')) closeMenu();
});
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && menu.getAttribute('aria-expanded') === 'true') {
    closeMenu();
    menu.focus();
  }
});

// A local walkthrough. Never contact a service or run a timer in the background.
const phases = [
  {
    title: 'Home Mac is active',
    detail: 'Home Mac keeps renewing permission to run SwiftBot. Backup Mac is ready and waiting.',
    home: 'Active', backup: 'Ready', next: 'Simulate an outage'
  },
  {
    title: 'Home Mac loses its connection',
    detail: 'Home Mac can’t renew. It must stop acting by its deadline. Ruru waits for the old permission to expire before granting another.',
    home: 'Unreachable', backup: 'Waiting', next: 'Let permission expire'
  },
  {
    title: 'Backup Mac takes over',
    detail: 'The previous permission has expired. Backup Mac requests and receives permission to run SwiftBot. Ruru records the switch.',
    home: 'Offline', backup: 'Active', next: 'Reconnect Home Mac'
  },
  {
    title: 'Home Mac returns on standby',
    detail: 'Backup Mac stays active. With automatic return enabled, compatible apps can hand control back after the active Mac finishes its work.',
    home: 'Ready', backup: 'Active', next: 'Restart demo'
  }
];
const simulation = document.querySelector('.simulation');
const statuses = simulation.querySelectorAll('small');
const next = simulation.querySelector('.next');
const steps = simulation.querySelectorAll('.steps button');
function showStep(index) {
  const step = phases[index];
  simulation.dataset.step = String(index);
  steps.forEach((button, i) => button.setAttribute('aria-pressed', String(index === i)));
  statuses[0].textContent = step.home;
  statuses[1].textContent = step.backup;
  simulation.querySelector('h3').textContent = step.title;
  simulation.querySelector('p').textContent = step.detail;
  next.querySelector('span').textContent = step.next;
}
steps.forEach((button, i) => button.addEventListener('click', () => showStep(i)));
next.addEventListener('click', () => showStep((Number(simulation.dataset.step) + 1) % phases.length));
next.hidden = simulation.querySelector('.steps').hidden = false;
showStep(0);

const screenLink = document.querySelector('.screen a');
const screenImage = screenLink.querySelector('img');
const previews = {
  mac: { alt: screenImage.alt, width: 2610, height: 1700 },
  desktop: { alt: 'WebUI service controls and activity, signed in as the owner', width: 1340, height: 920 },
  phone: { alt: 'WebUI service status and failover controls on a phone', width: 390, height: 844 }
};
function updateScreen() {
  const chapter = document.querySelector('.chapters details[open]');
  if (!chapter) return;
  const name = chapter.dataset.image;
  const file = name === 'mac' ? (dark() ? 'mac-dark.webp' : 'mac-light.webp') : webPreview(name);
  screenLink.classList.toggle('phone', name === 'phone');
  screenLink.setAttribute('aria-label', 'Enlarge preview of ' + chapter.querySelector('summary').textContent);
  screenLink.href = 'assets/' + file;
  Object.assign(screenImage, previews[name], { src: screenLink.href });
}
document.querySelectorAll('.chapters details').forEach(chapter => {
  chapter.addEventListener('toggle', updateScreen);
});
updateTheme();

const dialog = document.querySelector('dialog');
document.querySelectorAll('.zoom').forEach(link => {
  link.addEventListener('click', event => {
    if (!dialog.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    const preview = link.querySelector('img');
    Object.assign(dialog.querySelector('img'), {src: preview.currentSrc || preview.src, alt: preview.alt});
    dialog.showModal();
  });
});
dialog.addEventListener('click', event => {
  if (event.target === dialog) dialog.close();
});
