// Run with: node --test test/pages/webview/toy_frame_navigation_js_test.cjs
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname,
  '../../../lib/pages/webview/toy_frame_navigation.dart'), 'utf8')
  .split("const toyFrameNavigationScript = r'''")[1].split("'''")[0];

function fixture({ shellPath = '/toy/toys/bili.html',
  shellHost = 'https://www.bilibili.com', childHost = 'https://www.bilibilitoy.com',
  frameSrcHost = childHost, nested = false, activation = true } = {}) {
  const messages = [], originalOpens = [], queue = [];
  const create = (href, document, navigator) => {
    const listeners = new Map();
    const w = { location: new URL(href), document, navigator,
      addEventListener(type, fn, capture = false) {
        const callbacks = listeners.get(type) || [];
        callbacks.push({ fn, capture });
        listeners.set(type, callbacks);
      },
      dispatch(type, event) {
        const callbacks = [...(listeners.get(type) || [])]
          .sort((a,b) => Number(b.capture) - Number(a.capture));
        callbacks.forEach(({fn}) => fn(event));
      },
      open(...args) { originalOpens.push(args); return null; },
    };
    return w;
  };
  let shell, content;
  const shellHref = shellHost + shellPath;
  const childHref = childHost + '/toy/toys/123-v456/bili.html';
  const frame = { src: frameSrcHost + '/toy/toys/123-v456/bili.html' };
  shell = create(shellHref, { querySelector: selector =>
    selector === '.toy-shell-stage > iframe' ? frame : null }, {});
  content = create(childHref, { baseURI: childHref, querySelector: () => null },
    { userActivation: { isActive: activation } });
  shell.top = shell;
  // Distinct window proxies enforce origin and direct-source checks.
  const shellProxy = {
    postMessage(data,target) {
      if (target === shellHost) queue.push(() => shell.dispatch('message',
        { data, origin: childHost, source: contentProxy }));
    },
  };
  const contentProxy = {
    postMessage(data,target) {
      if (target === childHost) queue.push(() => content.dispatch('message',
        { data, origin: shellHost, source: shellProxy }));
    },
  };
  frame.contentWindow = contentProxy;
  content.parent = nested ? {} : shellProxy;
  content.top = shellProxy;
  shell.BiliFox = { postMessage: msg => messages.push(JSON.parse(msg.slice(msg.indexOf(':')+1))) };
  const run = w => vm.runInNewContext(source, {
    window: w, location: w.location, document: w.document, navigator: w.navigator,
    URL, Date, Object, JSON,
  });
  const drain = () => { while (queue.length) queue.shift()(); };
  run(shell);
  run(content);
  drain();
  function click(href, target = null, options = {}) {
    const a = { getAttribute: n => n === 'href' ? href : target,
      hasAttribute: n => n === 'download' && !!options.download };
    const event = { isTrusted: options.trusted !== false, defaultPrevented: !!options.prevented,
      button: 0, target: { closest: () => a },
      preventDefault() { this.defaultPrevented = true; } };
    content.dispatch('click',event);
    drain();
    return event.defaultPrevented;
  }
  return { messages, originalOpens, content, shell, contentProxy, drain, click };
}

test('relative HTML and fragment navigation stay in the original iframe', () => {
  const f = fixture();
  assert.equal(f.click('steam.html'),false);
  assert.equal(f.click('index.html?native=1'),false);
  assert.equal(f.click('#library'),false);
  assert.equal(f.messages.length,0);
});

test('explicit blank links and cross-origin clicks reach the managed browser', () => {
  const f = fixture();
  assert.equal(f.click('https://space.bilibili.com/13450091','_blank'),true);
  assert.equal(f.click('https://www.bilibili.com/toy/home/index.html'),true);
  assert.equal(f.click('steam.html','_blank'),true);
  assert.deepEqual(f.messages.map(m=>m.target),[
    'https://space.bilibili.com/13450091',
    'https://www.bilibili.com/toy/home/index.html',
    'https://www.bilibilitoy.com/toy/toys/123-v456/steam.html',
  ]);
});

test('window.open during user activation hands off without location fallback', () => {
  const f = fixture();
  const handle = f.content.open('https://www.bilibili.com/toy/home/index.html','_blank');
  f.drain();
  assert.ok(handle);
  assert.equal(f.originalOpens.length,0);
  assert.equal(f.messages[0].target,'https://www.bilibili.com/toy/home/index.html');
});

test('automatic popups, unsafe schemes, synthetic clicks and downloads are not forwarded', () => {
  const f = fixture({activation:false});
  assert.equal(f.content.open('https://example.org/','_blank'),null);
  f.drain();
  assert.equal(f.click('https://example.org/','_blank',{trusted:false}),false);
  assert.equal(f.click('https://example.org/','_blank',{download:true}),false);
  assert.equal(f.click('javascript:alert(1)','_blank'),false);
  assert.equal(f.click('https://user@example.org/','_blank'),false);
  assert.equal(f.messages.length,0);
  assert.equal(f.originalOpens.length,1);
});

test('ordinary pages, nested frames and mismatched origins cannot activate forwarding', () => {
  for (const options of [
    {shellPath:'/video/BV1xx411c7mD'},
    {shellHost:'https://example.org'},
    {childHost:'https://www.bilibilitoy.com.evil.test'},
    {frameSrcHost:'https://www.bebox.net'},
    {nested:true},
  ]) {
    const f = fixture(options);
    assert.equal(f.click('https://example.org/','_blank'),false);
    assert.equal(f.messages.length,0);
  }
});

test('parent ignores messages not sent by the actual Toy iframe', () => {
  const f = fixture();
  f.shell.dispatch('message',{
    data:{ns:'bilifox-toy-navigation-v1',type:'navigate',target:'https://example.org/'},
    source:{},origin:'https://www.bilibilitoy.com',
  });
  assert.equal(f.messages.length,0);
});
