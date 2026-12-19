// 화면 여러 곳에서 쓰는 작은 함수들

// KRWS 는 소수점이 없고 1 KRWS = 1원이라 그대로 원으로 보여 준다
export function won(n) {
  if (n === undefined || n === null) return "-";
  return Number(n).toLocaleString("ko-KR") + "원";
}

export function short(addr) {
  if (!addr) return "";
  return addr.slice(0, 6) + "…" + addr.slice(-4);
}

// 블록체인 시각(초)을 한국 시각 글자로
export function time(sec) {
  if (!sec || Number(sec) === 0) return "-";
  return new Date(Number(sec) * 1000).toLocaleString("ko-KR", { dateStyle: "short", timeStyle: "short" });
}

// 남은 초를 "2일 3시간" 처럼
export function left(sec) {
  let s = Number(sec);
  if (s <= 0) return "지남";
  const d = Math.floor(s / 86400);
  s -= d * 86400;
  const h = Math.floor(s / 3600);
  s -= h * 3600;
  const m = Math.floor(s / 60);
  if (d > 0) return `${d}일 ${h}시간`;
  if (h > 0) return `${h}시간 ${m}분`;
  return `${m}분`;
}

// 거래가 막혔을 때 컨트랙트가 돌려준 이유(NOT_SIGNER 같은 것)만 뽑는다
export function reason(e) {
  const text = e?.shortMessage || e?.message || String(e);
  const m = text.match(/reverted with reason string '([^']+)'/) || text.match(/reason:\s*([A-Z_]+)/) || text.match(/\b([A-Z][A-Z_]{3,})\b/);
  return m ? m[1] : text.split("\n")[0];
}
