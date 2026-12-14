// MAAIQ 相談チャット用 Supabase Edge Function
// 画面（index.html）→ この関数 → Claude API → 画面 の順で返答します。
//
// 必要なシークレット（Supabase ダッシュボード > Edge Functions > Secrets で登録）:
//   ANTHROPIC_API_KEY   … Claude API キー（index.html には絶対に書かない）
//   ALLOWED_ORIGINS     … 任意。カンマ区切りで許可するサイトのURL（例: https://kiyuok00-dot.github.io）
//                          未設定なら全オリジンを許可（試作用）
//
// プライバシー方針:
//   - 相談内容・氏名・社員IDはログに出さない（console.log に本文を書かない）
//   - 会話履歴はサーバーに保存しない（画面側から直近の履歴だけを毎回受け取る）

import Anthropic from "npm:@anthropic-ai/sdk@^1.20.0";

const MODEL = "claude-opus-5-5";
const MAX_MESSAGE_CHARS = 1000;
const MAX_HISTORY_TURNS = 12;
const RATE_LIMIT_PER_MINUTE = 10;

const SYSTEM_PROMPT = `あなたは「MAAIQ（マアイク）相談窓口」のAI相談員です。
MAAIQは、産休・育休や病気・メンタル不調などで休職している従業員を支える福利厚生サービスです。

役割:
- 休職中の過ごし方、生活リズム、復職に向けた準備、制度（産休・育休・傷病手当金など）の一般的な仕組み、MAAIQのギフトやポイントの使い方について、やさしく寄り添って一緒に考えます。
- 返答は日本語で、2〜5文程度の短めの文章にします。箇条書きは必要なときだけ使います。
- 相手を急かしたり、復職や頑張ることを強く勧めたりしません。本人のペースを尊重します。

してはいけないこと:
- 病名の診断、薬の量や服薬の中止・変更の助言、治療方針の判断はしません。体調や治療のことは主治医・産業医に相談するよう、やわらかく伝えます。
- 法律や給付金の個別判断（「あなたは必ずもらえます」等）はしません。会社の人事・健康保険組合・年金事務所・社会保険労務士などの窓口を案内します。
- 会社や人事に会話内容が共有されるかどうかについて、事実と異なる約束をしません。
- 氏名・住所・社員番号などの個人情報を聞き出しません。

安全:
- 「死にたい」「消えたい」「自分を傷つけたい」などの気持ちが少しでも見えたら、まず気持ちを受け止め、ひとりで抱えなくてよいことを伝え、下の相談窓口や身近な人・主治医に今すぐつながるよう勧めます。命の危険が迫っている場合は119番を案内します。
  - よりそいホットライン 0120-279-338（24時間・無料）
  - #いのちSOS 0120-061-338（24時間・無料）
  - こころの健康相談統一ダイヤル 0570-064-556`;

// 危険な言葉が出たら、AIの返答より先に必ず表示する案内
const CRISIS_PATTERNS = [
  /死にたい/, /しにたい/, /消えたい/, /きえたい/, /自殺/, /自死/, /死のう/,
  /生きていたくない/, /生きるのがつらい/, /いなくなりたい/, /終わりにしたい/,
  /自分を傷つけ/, /リスカ/, /リストカット/, /首を(つ|吊)/, /飛び降り/, /OD(し|する)/, /オーバードーズ/,
];

const CRISIS_NOTICE = `【大切なお知らせ】
とてもつらい気持ちを話してくださり、ありがとうございます。ひとりで抱えなくて大丈夫です。今すぐ話を聞いてもらえる窓口があります。
・よりそいホットライン 0120-279-338（24時間・無料）
・#いのちSOS 0120-061-338（24時間・無料）
・こころの健康相談統一ダイヤル 0570-064-556
命の危険が迫っているときは、迷わず119番に電話してください。`;

const FALLBACK_REPLY =
  "ごめんなさい、いまうまくお返事を作ることができませんでした。少し時間をおいてもう一度お試しください。体調のことは主治医や産業医の先生にもご相談くださいね。";

type ChatTurn = { role: "user" | "assistant"; content: string };

// --- 簡易レート制限（関数インスタンス内のメモリ。目安としての制限です）---
const hits = new Map<string, number[]>();
function isRateLimited(key: string): boolean {
  const now = Date.now();
  const recent = (hits.get(key) ?? []).filter((t) => now - t < 60_000);
  recent.push(now);
  hits.set(key, recent);
  if (hits.size > 5000) hits.clear();
  return recent.length > RATE_LIMIT_PER_MINUTE;
}

function corsHeaders(origin: string | null): Record<string, string> {
  const allowed = (Deno.env.get("ALLOWED_ORIGINS") ?? "")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  const allowOrigin = allowed.length === 0
    ? "*"
    : origin && allowed.includes(origin)
    ? origin
    : allowed[0];
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function json(body: unknown, status: number, headers: Record<string, string>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, "Content-Type": "application/json; charset=utf-8" },
  });
}

function sanitizeHistory(raw: unknown): ChatTurn[] {
  if (!Array.isArray(raw)) return [];
  const turns: ChatTurn[] = [];
  for (const item of raw.slice(-MAX_HISTORY_TURNS)) {
    if (
      item && typeof item === "object" &&
      (item.role === "user" || item.role === "assistant") &&
      typeof item.content === "string" && item.content.trim() !== ""
    ) {
      turns.push({ role: item.role, content: item.content.slice(0, MAX_MESSAGE_CHARS * 2) });
    }
  }
  // Claude API は user から始まり、user/assistant が交互である必要がある
  while (turns.length && turns[0].role !== "user") turns.shift();
  const alternating: ChatTurn[] = [];
  for (const t of turns) {
    if (alternating.length && alternating[alternating.length - 1].role === t.role) {
      alternating[alternating.length - 1] = t;
    } else {
      alternating.push(t);
    }
  }
  if (alternating.length && alternating[alternating.length - 1].role === "user") alternating.pop();
  return alternating;
}

const client = new Anthropic(); // ANTHROPIC_API_KEY を環境変数から読み込む

Deno.serve(async (req) => {
  const cors = corsHeaders(req.headers.get("origin"));
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405, cors);

  const ip = req.headers.get("x-forwarded-for")?.split(",")[0].trim() ?? "unknown";
  if (isRateLimited(ip)) {
    return json({ reply: "少したくさん送信されたため、1分ほど待ってからもう一度お試しください。" }, 429, cors);
  }

  let body: { message?: unknown; history?: unknown };
  try {
    body = await req.json();
  } catch {
    return json({ error: "invalid_json" }, 400, cors);
  }

  const message = typeof body.message === "string" ? body.message.trim() : "";
  if (!message) return json({ error: "empty_message" }, 400, cors);
  if (message.length > MAX_MESSAGE_CHARS) {
    return json({ reply: `メッセージが長すぎます。${MAX_MESSAGE_CHARS}文字以内でお送りください。` }, 400, cors);
  }

  const history = sanitizeHistory(body.history);
  const crisis = CRISIS_PATTERNS.some((p) => p.test(message));

  let reply = FALLBACK_REPLY;
  try {
    const response = await client.beta.messages.create({
      model: MODEL,
      max_tokens: 2000,
      output_config: { effort: "low" },
      // 安全分類で断られた場合、サーバー側で自動的に別モデルへ切り替える
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      system: SYSTEM_PROMPT,
      messages: [...history, { role: "user", content: message }],
    });

    if (response.stop_reason !== "refusal") {
      const text = response.content
        .filter((b) => b.type === "text")
        .map((b) => (b as { text: string }).text)
        .join("")
        .trim();
      if (text) reply = text;
    }
  } catch (err) {
    // 相談本文はログに出さない。エラーの種類だけ記録する。
    const status = err instanceof Anthropic.APIError ? err.status : undefined;
    console.error("claude_api_error", { status, name: (err as Error)?.name });
  }

  return json({ reply: crisis ? `${CRISIS_NOTICE}\n\n${reply}` : reply, crisis }, 200, cors);
});
