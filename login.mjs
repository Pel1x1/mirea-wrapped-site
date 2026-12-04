// Вход в Пульс РТУ МИРЭА через SSO и сохранение куки для gen.py.
//
//   npm i playwright && npx playwright install chromium
//   PULSE_LOGIN=почта@edu.mirea.ru PULSE_PASSWORD=... node login.mjs
//
// Скрипт заполняет логин и пароль, а когда SSO попросит код из почты, ждёт файл code.txt
// рядом со скриптом (до 10 минут). Человек присылает код, агент кладёт его в code.txt.
// Результат: cookie.txt (кука) и student.txt (id студента). Пароль и куку скрипт не печатает.
import { chromium } from 'playwright';
import fs from 'node:fs';

const LOGIN = process.env.PULSE_LOGIN, PASSWORD = process.env.PULSE_PASSWORD;
if (!LOGIN || !PASSWORD) { console.error('нужны PULSE_LOGIN и PULSE_PASSWORD'); process.exit(1); }
const sleep = ms => new Promise(r => setTimeout(r, ms));

const browser = await chromium.launch();
const page = await browser.newPage();
try {
  await page.goto('https://pulse.mirea.ru/', { waitUntil: 'networkidle' });
  await page.getByText('Войти через SSO').click();
  await page.waitForSelector('#username', { timeout: 30000 });
  await page.fill('#username', LOGIN);
  await page.fill('#password', PASSWORD);
  await page.keyboard.press('Enter');

  // дальше бывает: код из почты (#emailCode), экран «Подтверждение через МАКС» (кнопка skip) или сразу Пульс
  for (let i = 0; i < 300; i++) {
    const url = page.url();
    if (url.startsWith('https://pulse.mirea.ru/') && !url.includes('/login')) break;
    if (await page.$('#emailCode')) {
      const hint = (await page.textContent('body')).match(/Введите код[^\n]*/);
      console.log('SSO ждёт код из почты:', hint ? hint[0].trim() : '');
      console.log('положите код в code.txt рядом со скриптом');
      fs.rmSync('code.txt', { force: true });
      let code = null;
      for (let k = 0; k < 600 && !code; k++) { await sleep(1000); if (fs.existsSync('code.txt')) code = fs.readFileSync('code.txt', 'utf8').trim(); }
      if (!code) throw new Error('код так и не пришёл (10 минут)');
      fs.rmSync('code.txt', { force: true });
      await page.fill('#emailCode', code);
      await page.keyboard.press('Enter');
      await sleep(4000);
      continue;
    }
    const skip = await page.$('button[name=skip], input[name=skip]');
    if (skip) { await skip.click(); await sleep(4000); continue; }
    const err = await page.$('.alert-error, #input-error, .kc-feedback-text');
    if (err) throw new Error('SSO: ' + (await err.textContent()).trim());
    await sleep(1000);
  }
  if (!page.url().startsWith('https://pulse.mirea.ru/')) throw new Error('не удалось войти, адрес: ' + page.url());

  const ck = (await page.context().cookies('https://pulse.mirea.ru')).find(c => c.name === 'Pulse.Auth.Cookie');
  if (!ck) throw new Error('нет куки Pulse.Auth.Cookie');
  fs.writeFileSync('cookie.txt', ck.value, { mode: 0o600 });
  console.log('кука сохранена в cookie.txt, действует до', new Date(ck.expires * 1000).toLocaleDateString('ru-RU'));

  // id студента: открываем любую дисциплину, он в адресе /services/merged-disciplines/<id>/<дисциплина>
  await page.goto('https://pulse.mirea.ru/services/disciplines', { waitUntil: 'networkidle' });
  await sleep(2000);
  const req = page.waitForRequest(r => r.url().includes('GetAttendancesAndLRSByDisciplinesIds'), { timeout: 20000 }).catch(() => null);
  await page.locator('text=Посещения').first().click();
  await sleep(3000);
  let student = (page.url().match(/merged-disciplines\/([0-9a-f-]{36})\//) || [])[1];
  if (!student) {
    const r = await req; const body = r && r.postDataBuffer();
    const ids = body ? [...body.toString('latin1').matchAll(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g)].map(m => m[0]) : [];
    student = ids[ids.length - 1];
  }
  if (!student) throw new Error('не нашёл id студента: откройте любую дисциплину вручную и возьмите id из адреса');
  fs.writeFileSync('student.txt', student);
  console.log('id студента сохранён в student.txt');
} catch (e) {
  await page.screenshot({ path: 'login-error.png' }).catch(() => {});
  console.error('ошибка:', e.message, '(скриншот: login-error.png)');
  process.exitCode = 1;
} finally {
  await browser.close();
}
