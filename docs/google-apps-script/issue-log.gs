/**
 * MAAIQ 発行記録をスプレッドシートに1行ずつ追加するスクリプト
 *
 * Supabase の Database Webhook（maaiq_issue_log への INSERT）から呼ばれます。
 * 受け取るのは「日時・会社名・人数・照合番号」と「申込日時・会社名・申込番号」だけです。
 * コード本体・お届け先・従業員の情報は届きません。
 *
 * 合言葉（トークン）はこのファイルに書かず、
 * Apps Script の「プロジェクトの設定 → スクリプト プロパティ」に MAAIQ_TOKEN として保存してください。
 */

const SHEET_NAME = '発行記録';
const HEADER = ['発行日時', '会社名', '人数', '照合番号'];

function doPost(e) {
  const token = PropertiesService.getScriptProperties().getProperty('MAAIQ_TOKEN');
  if (!token || !e || !e.parameter || e.parameter.token !== token) {
    return reply_({ ok: false });
  }

  let payload;
  try {
    payload = JSON.parse(e.postData.contents);
  } catch (err) {
    return reply_({ ok: false });
  }
  if (payload.type !== 'INSERT' || !payload.record) {
    return reply_({ ok: false });
  }
  if (payload.table === 'maaiq_order_log') {
    return handleOrder_(payload.record);
  }
  if (payload.table !== 'maaiq_issue_log') {
    return reply_({ ok: false });
  }

  const r = payload.record;
  const lock = LockService.getScriptLock();
  lock.waitLock(10000);
  try {
    const sheet = getSheet_();
    // 同じ照合番号が二重に届いたときは追加しない
    const refs = sheet.getLastRow() > 1 ? sheet.getRange(2, 4, sheet.getLastRow() - 1, 1).getValues().flat() : [];
    if (refs.indexOf(r.ref_no) === -1) {
      sheet.appendRow([
        Utilities.formatDate(new Date(r.issued_at), 'Asia/Tokyo', 'yyyy/MM/dd HH:mm'),
        safeText_(r.company),
        Number(r.count) || 1,
        safeText_(r.ref_no)
      ]);
    }
  } finally {
    lock.releaseLock();
  }
  return reply_({ ok: true });
}

function getSheet_(name, header) {
  const book = SpreadsheetApp.getActiveSpreadsheet();
  const sheetName = name || SHEET_NAME;
  const sheet = book.getSheetByName(sheetName) || book.insertSheet(sheetName);
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(header || HEADER);
    sheet.setFrozenRows(1);
  }
  return sheet;
}

// 新しい申込：シートに1行足して、運営にメールでお知らせする。
// 届くのは「日時・会社名・申込番号」だけ。お届け先（氏名・住所・電話番号）は運営サイトでだけ見られます。
const ORDER_SHEET_NAME = '申込のお知らせ';
const ORDER_HEADER = ['申込日時', '会社名', '申込番号'];

function handleOrder_(r) {
  const lock = LockService.getScriptLock();
  lock.waitLock(10000);
  let isNew = false;
  const when = Utilities.formatDate(new Date(r.ordered_at), 'Asia/Tokyo', 'yyyy/MM/dd HH:mm');
  try {
    const sheet = getSheet_(ORDER_SHEET_NAME, ORDER_HEADER);
    const orders = sheet.getLastRow() > 1 ? sheet.getRange(2, 3, sheet.getLastRow() - 1, 1).getValues().flat() : [];
    if (orders.indexOf(r.order_no) === -1) {
      sheet.appendRow([when, safeText_(r.company), safeText_(r.order_no)]);
      isNew = true;
    }
  } finally {
    lock.releaseLock();
  }

  // 同じ申込が二重に届いたときは、メールを2回送らない
  const to = PropertiesService.getScriptProperties().getProperty('MAAIQ_NOTIFY_EMAIL');
  if (isNew && to) {
    MailApp.sendEmail({
      to: to,
      subject: '【MAAIQ】新しいギフトの申込があります',
      body: [
        '新しいギフトの申込がありました。',
        '',
        `申込日時：${when}`,
        `会社名：${String(r.company || '').slice(0, 100)}`,
        `申込番号：${String(r.order_no || '').slice(0, 40)}`,
        '',
        '選ばれたギフトとお届け先は、運営サイトの「申込・キー一覧」で確認してください。',
        '（お届け先はこのメールには入れていません）'
      ].join('\n')
    });
  }
  return reply_({ ok: true });
}

// 「=」などで始まる文字が数式として動かないようにする
function safeText_(value) {
  const text = String(value == null ? '' : value).slice(0, 100);
  return /^[=+\-@]/.test(text) ? "'" + text : text;
}

function reply_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
