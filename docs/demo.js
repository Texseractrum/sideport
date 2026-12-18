// The demo only changes text. It never contacts a device or requests local access.
const byId = id => document.getElementById(id);
const views = {
  laptop: ['MacBook Pro', 'Local network', 'Sideport would open Apple Screen Sharing over the local network and request one High Performance display. Apple handles sign-in.'],
  mini: ['Mac mini', 'Tailscale backup', 'Here the local address didn’t respond. Sideport would open Screen Sharing using the saved Tailscale address instead.'],
  add: ['Add a device', 'Save a Mac by name', 'Give it a name, a local address like studio.local and an optional backup address. High Performance is on by default.'],
  settings: ['Settings', 'Open at login', 'Use the gear menu to launch Sideport at login, refresh saved devices or open the device manager.'],
  'local-options': ['MacBook Pro', 'Your first shortcut', 'Option-click the menu bar icon to open the first Mac directly. Device options also let you choose a route or copy a Terminal command.'],
  'remote-options': ['Mac mini', 'Choose a route', 'Pick a saved address for this connection, or choose “Use for Option-click” to make the Mac mini your first shortcut.'],
  agent: ['Agent access', 'Optional browser and app tools', 'After separate SSH and Aside setup, you can check the desktop and browser status or copy an MCP command. Screen sharing alone grants no agent access.']
};
const home = byId('home'), detail = byId('detail'), panel = byId('panel');
const toggle = byId('toggle'), hint = byId('hint'), startHint = hint.textContent;
let opener;
function reset() {
  home.hidden = false;
  detail.hidden = true;
  hint.textContent = startHint;
  opener?.focus({preventScroll:true});
}
function showPanel(open) {
  toggle.setAttribute('aria-expanded',String(open));
  panel.hidden = !open;
  hint.textContent = !open ? 'Click the Sideport icon to reopen the menu' : (detail.hidden ? startHint : 'Preview only. No connection was made.');
}
for (const button of document.querySelectorAll('[data-view]')) {
  button.addEventListener('click', () => {
    opener = button;
    const [title, subtitle, text] = views[button.dataset.view];
    byId('view-title').textContent = title;
    byId('view-subtitle').textContent = subtitle;
    byId('explanation').textContent = text;
    home.hidden = true;
    detail.hidden = false;
    hint.textContent = 'Preview only. No connection was made.';
    byId('return').focus({preventScroll:true});
  });
}
byId('again').addEventListener('click',reset);
byId('return').addEventListener('click',reset);
toggle.addEventListener('click',()=>showPanel(panel.hidden));
panel.addEventListener('keydown',event=>{
  if (event.key !== 'Escape') return;
  if (!detail.hidden) reset();
  else { showPanel(false); toggle.focus({preventScroll:true}); }
});
