/**
 * MAAIQ 発行記録をスプレッドシートに1行ずつ追加するスクリプト
 *
 * Supabase の Database Webhook（maaiq_issue_log への INSERT）から呼ばれます。
 * 受け取るのは「日時・会社名・人数・照合番号」だけです。コード本体や従業員の情報は届きません。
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
  if (payload.type !== 'INSERT' || payload.table !== 'maaiq_issue_log' || !payload.record) {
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

function getSheet_() {
  const book = SpreadsheetApp.getActiveSpreadsheet();
  const sheet = book.getSheetByName(SHEET_NAME) || book.insertSheet(SHEET_NAME);
  if (sheet.getLastRow() === 0) {
    sheet.appendRow(HEADER);
    sheet.setFrozenRows(1);
  }
  return sheet;
}

// 「=」などで始まる文字が数式として動かないようにする
function safeText_(value) {
  const text = String(value == null ? '' : value).slice(0, 100);
  return /^[=+\-@]/.test(text) ? "'" + text : text;
}

function reply_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
