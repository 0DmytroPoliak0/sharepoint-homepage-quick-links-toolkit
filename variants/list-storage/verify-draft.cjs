const fs = require('fs');
const path = require('path');
const Module = require('module');
const assert = require('node:assert/strict');

const repo = 'workspace';
const ts = require(path.join(repo, 'node_modules/typescript'));
const original = path.join(repo, 'src/webparts/myFavourites/services/FavouritesStorageService.ts');
const candidate = fs.readFileSync(path.join(__dirname, 'FavouritesStorageService.ts'), 'utf8');
const norm = (name) => path.resolve(name).toLowerCase();
const overlays = new Map([[norm(original), candidate]]);
for (const relative of [
  'src/webparts/myFavourites/MyFavouritesWebPart.ts',
  'src/webparts/addFavourite/AddFavouriteWebPart.ts'
]) {
  const filename = path.join(repo, relative);
  const text = fs.readFileSync(filename, 'utf8');
  overlays.set(norm(filename), text.replace(
    /resolveEntraUserId\(this\.context\),\s*this\.context\.pageContext\.user\.loginName/g,
    'resolveEntraUserId(this.context)'
  ));
}

async function verify() {
  if (!process.argv.includes('--runtime-only')) {
  const configPath = path.join(repo, 'tsconfig.json');
  const config = ts.readConfigFile(configPath, ts.sys.readFile);
  if (config.error) throw new Error(ts.flattenDiagnosticMessageText(config.error.messageText, '\n'));
  const parsed = ts.parseJsonConfigFileContent(config.config, ts.sys, repo, {
    noEmit: true, incremental: false
  }, configPath);
  const host = ts.createCompilerHost(parsed.options);
  const originalRead = host.readFile.bind(host);
  host.readFile = (name) => overlays.get(norm(name)) ?? originalRead(name);
  const program = ts.createProgram(parsed.fileNames, parsed.options, host);
  const errors = ts.getPreEmitDiagnostics(program).filter(d => d.category === ts.DiagnosticCategory.Error);
  if (errors.length) {
    console.log(ts.formatDiagnosticsWithColorAndContext(errors, {
      getCanonicalFileName: f => f, getCurrentDirectory: () => repo, getNewLine: () => '\n'
    }));
    throw new Error('Draft TypeScript check failed.');
  }
  console.log('PASS: project TypeScript check with draft and constructor edits overlaid in memory.');

  const { ESLint } = require(path.join(repo, 'node_modules/eslint'));
  const eslint = new ESLint({ cwd: repo });
  const lintResults = await eslint.lintText(candidate, { filePath: original });
  for (const result of lintResults) {
    for (const issue of result.messages) console.log(`LINT ${issue.line}:${issue.column} ${issue.ruleId} ${issue.message}`);
    if (result.errorCount) throw new Error('Draft lint check failed.');
  }
  console.log('PASS: draft lint check.');
  }

  const cache = new Map();
  const load = (filename) => {
    filename = path.resolve(filename);
    if (cache.has(filename)) return cache.get(filename).exports;
    const module = new Module(filename);
    module.filename = filename;
    module.paths = Module._nodeModulePaths(path.dirname(filename));
    module.require = (name) => {
      if (name === '@microsoft/sp-http') return { SPHttpClient: { configurations: { v1: {} } } };
      if (name.startsWith('.')) {
        const target = path.resolve(path.dirname(filename), name);
        if (fs.existsSync(target + '.ts')) return load(target + '.ts');
      }
      return require(require.resolve(name, { paths: [path.dirname(filename)] }));
    };
    cache.set(filename, module);
    const source = overlays.get(norm(filename)) ?? fs.readFileSync(filename, 'utf8');
    const output = ts.transpileModule(source, {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
    }).outputText;
    module._compile(output, filename);
    return module.exports;
  };
  const { FavouritesStorageService } = load(original);
  const userKey = 'sample-user';
  const filename = userKey + '.json';
  const metadata = {
    Id: '03d225ef-8045-45e3-9da9-453d5163c25d', BaseTemplate: 100,
    EnableAttachments: true, ListItemEntityTypeFullName: 'SP.Data.PulseHomepageQuickLinksListItem',
    RootFolder: { ServerRelativeUrl: '/sites/pulse-FH/Lists/PulseHomepageQuickLinks' }
  };
  const response = (body, status = 200) => ({
    ok: status >= 200 && status < 300, status, statusText: 'mock',
    json: async () => typeof body === 'string' ? JSON.parse(body) : body,
    text: async () => typeof body === 'string' ? body : JSON.stringify(body)
  });
  function setup(options = {}) {
    const state = { records: [], calls: [], fail: undefined, metadata: structuredClone(metadata), ...options };
    const client = {
      get: async (url) => {
        state.calls.push({ method: 'GET', url });
        if (state.fail?.(url, 'GET')) return response({ error: { message: 'blocked' } }, 403);
        if (url.includes('/GetList(')) return response(state.metadata);
        if (url.includes('/currentuser')) return response({ Id: 7 });
        if (url.includes('/items?')) {
          const filter = new URL(url).searchParams.get('$filter');
          assert.equal(filter, `Title eq '${userKey}' and AuthorId eq 7`);
          return response({ value: state.records.filter(r => r.Title === userKey && r.AuthorId === 7)
            .slice(0, 2).map(({ Id, AuthorId, Title }) => ({ Id, AuthorId, Title })) });
        }
        const match = url.match(/\/items\((\d+)\)/);
        const item = state.records.find(r => r.Id === Number(match?.[1]));
        if (!item) return response({}, 404);
        if (url.includes('/$value')) return response(item.files[filename] ?? '', filename in item.files ? 200 : 404);
        if (url.includes('/AttachmentFiles?')) return response({ value: Object.keys(item.files).map(FileName => ({ FileName })) });
        throw new Error('Unexpected GET ' + url);
      },
      post: async (url, config, request) => {
        state.calls.push({ method: 'POST', url, request });
        if (state.fail?.(url, 'POST')) return response({ error: { message: 'blocked' } }, 403);
        if (url.endsWith('/items')) {
          const body = JSON.parse(request.body);
          assert.equal(body.Title, userKey);
          assert.equal(body.__metadata.type, metadata.ListItemEntityTypeFullName);
          assert.equal(body.AuthorId, undefined);
          state.records.push({ Id: 1 + Math.max(0, ...state.records.map(r => r.Id)), AuthorId: 7, Title: body.Title, files: {} });
          return response({}, 201);
        }
        const id = Number(url.match(/\/items\((\d+)\)/)?.[1]);
        const item = state.records.find(r => r.Id === id);
        assert.ok(item);
        assert.equal(item.AuthorId, 7);
        if (url.includes('/$value')) {
          assert.equal(request.headers['X-HTTP-Method'], 'PUT');
          assert.ok(filename in item.files);
        } else {
          assert.ok(url.includes('/AttachmentFiles/add('));
          assert.equal(request.headers['X-HTTP-Method'], undefined);
          assert.equal(filename in item.files, false);
        }
        item.files[filename] = request.body;
        return response({}, 200);
      }
    };
    const create = () => new FavouritesStorageService({ spHttpClient: client },
      'https://example.sharepoint.com/sites/sample-6a32ecd0', userKey);
    return { state, create, service: create() };
  }
  const favourite = { id: 'fav-1', title: 'Test', url: 'https://example.com', description: 'Saved test', source: 'manual' };
  let count = 0;
  const test = async (name, action) => { await action(); count++; console.log('PASS: ' + name); };

  await test('missing record returns first-use state without creating anything', async () => {
    const { service, state } = setup();
    assert.deepEqual(await service.loadFavourites(), { items: [], fileExists: false });
    assert.equal(state.calls.some(c => c.method === 'POST'), false);
  });
  await test('first save creates owned item and attachment; reload preserves JSON fields', async () => {
    const { service, state } = setup();
    await service.saveFavourites([favourite]);
    assert.equal(state.records.length, 1);
    const loaded = await service.loadFavourites();
    assert.equal(loaded.fileExists, true);
    assert.equal(loaded.items[0].title, favourite.title);
    assert.equal(loaded.items[0].url, favourite.url);
  });
  await test('repeat save and removing all favourites update attachment without deleting', async () => {
    const { service, state } = setup();
    await service.saveFavourites([favourite]);
    await service.saveFavourites([]);
    assert.equal(state.records.length, 1);
    assert.deepEqual(await service.loadFavourites(), { items: [], fileExists: true });
    assert.equal(state.calls.filter(c => c.request?.headers['X-HTTP-Method'] === 'PUT').length, 1);
    assert.equal(state.calls.some(c => c.request?.headers['X-HTTP-Method'] === 'DELETE'), false);
  });
  await test('a record created by someone else with the same title is not read or overwritten', async () => {
    const other = { Id: 10, AuthorId: 99, Title: userKey, files: { [filename]: 'other user data' } };
    const { service, state } = setup({ records: [other] });
    assert.equal((await service.loadFavourites()).fileExists, false);
    await service.saveFavourites([favourite]);
    assert.equal(other.files[filename], 'other user data');
    assert.equal(state.records.length, 2);
  });
  await test('overlapping first saves through two service instances reuse one row', async () => {
    const { service, create, state } = setup();
    await Promise.all([service.saveFavourites([favourite]), create().saveFavourites([])]);
    assert.equal(state.records.length, 1);
    assert.equal(state.calls.filter(c => c.url.endsWith('/items') && c.method === 'POST').length, 1);
  });
  await test('forbidden reads fail rather than returning first-use state', async () => {
    const { service, state } = setup();
    state.fail = url => url.includes('/items?');
    await assert.rejects(service.loadFavourites(), /403/);
    assert.equal(state.calls.some(c => c.method === 'POST'), false);
  });
  await test('failed attachment upload is reported and retry reuses the empty row', async () => {
    const { service, state } = setup();
    state.fail = (url, method) => method === 'POST' && url.includes('/AttachmentFiles/add(');
    await assert.rejects(service.saveFavourites([favourite]), /403/);
    assert.equal(state.records.length, 1);
    state.fail = undefined;
    await service.saveFavourites([favourite]);
    assert.equal(state.records.length, 1);
    assert.equal((await service.loadFavourites()).items.length, 1);
  });
  await test('failed updates preserve the previous attachment and report failure', async () => {
    const { service, state } = setup();
    await service.saveFavourites([favourite]);
    state.fail = (url, method) => method === 'POST' && url.includes('/$value');
    await assert.rejects(service.saveFavourites([]), /403/);
    state.fail = undefined;
    assert.equal((await service.loadFavourites()).items.length, 1);
  });
  await test('malformed attachment content is not silently treated as empty', async () => {
    const { service, state } = setup();
    await service.saveFavourites([]);
    state.records[0].files[filename] = '<html>Access denied</html>';
    await assert.rejects(service.loadFavourites(), /invalid JSON/);
  });
  await test('unexpected attachment names stop accidental initialization', async () => {
    const { service } = setup({ records: [{ Id: 1, AuthorId: 7, Title: userKey, files: { 'unexpected.json': '{}' } }] });
    await assert.rejects(service.loadFavourites(), /unexpected attachment/);
    await assert.rejects(service.saveFavourites([]), /unexpected attachment/);
  });
  await test('duplicate owned records fail clearly instead of choosing one', async () => {
    const { service } = setup({ records: [1, 2].map(Id => ({ Id, AuthorId: 7, Title: userKey, files: {} })) });
    await assert.rejects(service.loadFavourites(), /More than one/);
    await assert.rejects(service.saveFavourites([]), /More than one/);
  });
  await test('disabled attachments and an old library are rejected', async () => {
    for (const changes of [{ EnableAttachments: false }, { BaseTemplate: 101 }]) {
      const { service } = setup({ metadata: { ...structuredClone(metadata), ...changes } });
      await assert.rejects(service.loadFavourites());
    }
  });
  console.log(`${count} focused storage checks passed. No application files or SharePoint data changed.`);
}
verify().catch(err => { console.error(err); process.exitCode = 1; });
