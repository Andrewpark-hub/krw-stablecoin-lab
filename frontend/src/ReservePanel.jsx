import { useEffect, useState } from "react";
import { KRWS_ADDRESS, krwsAbi } from "./contracts.js";
import { left, time, won } from "./format.js";
import Mark from "./Mark.jsx";

const krws = { address: KRWS_ADDRESS, abi: krwsAbi };

// 지급준비 검증 화면: 감사인이 보고한 은행 잔고와 지금까지 찍힌 양을 비교한다.
// 화면의 계산은 KRWS.issue() 의 검사 순서를 그대로 따라 했다.
function ReservePanel({ client, account, refreshKey, send, busy }) {
  const [d, setD] = useState(null);
  const [amount, setAmount] = useState("");

  useEffect(() => {
    async function load() {
      const names = ["reserve", "reserveUpdatedAt", "REPORT_VALID_FOR", "totalSupply", "DAILY_ISSUE_LIMIT", "issuedDay", "issuedToday", "paused", "auditor"];
      const values = await Promise.all(names.map((functionName) => client.readContract({ ...krws, functionName })));
      const data = {};
      names.forEach((n, i) => (data[n] = values[i]));
      setD(data);
    }
    load();
  }, [client, refreshKey]);

  if (!d) return <p className="card">불러오는 중…</p>;

  const now = BigInt(Math.floor(Date.now() / 1000));
  const today = now / 86400n;

  const validUntil = d.reserveUpdatedAt + d.REPORT_VALID_FOR;
  const reportOk = d.reserveUpdatedAt > 0n && now <= validUntil;
  const coverOk = d.reserve >= d.totalSupply;
  // 날이 바뀌었으면 컨트랙트도 오늘 발행량을 0으로 다시 센다
  const usedToday = d.issuedDay === today ? d.issuedToday : 0n;
  const reserveRoom = coverOk ? d.reserve - d.totalSupply : 0n;
  const limitRoom = d.DAILY_ISSUE_LIMIT - usedToday;
  const canIssue = reportOk && !d.paused ? (reserveRoom < limitRoom ? reserveRoom : limitRoom) : 0n;

  // 담보율: 소수점 한 자리까지
  const ratio = d.totalSupply > 0n ? Number((d.reserve * 1000n) / d.totalSupply) / 10 : null;
  const supplyWidth = d.reserve > 0n ? Math.min(100, Number((d.totalSupply * 100n) / d.reserve)) : 100;
  const limitWidth = Number((usedToday * 100n) / d.DAILY_ISSUE_LIMIT);

  const checks = [
    { ok: coverOk, label: "준비금 ≥ 총 발행량", detail: `${won(d.reserve)} ≥ ${won(d.totalSupply)}` },
    {
      ok: reportOk,
      label: "감사인 보고가 24시간 안",
      detail: d.reserveUpdatedAt > 0n ? `보고 ${time(d.reserveUpdatedAt)}, ${reportOk ? left(validUntil - now) + " 남음" : "만료됨"}` : "보고 없음",
    },
    { ok: !d.paused, label: "긴급 정지 아님", detail: d.paused ? "정지 중" : "정상" },
  ];
  const allOk = checks.every((c) => c.ok);

  const isAuditor = account && account.toLowerCase() === d.auditor.toLowerCase();

  async function report(e) {
    e.preventDefault();
    if (!amount) return;
    const ok = await send("준비금 보고", krws, "reportReserve", [BigInt(amount)]);
    if (ok) setAmount("");
  }

  return (
    <section className="grid">
      <div className={`card verdict ${allOk ? "good" : "bad"}`}>
        <p className="label">검증 결과</p>
        <p className="big">{allOk ? "발행 가능 상태" : "발행 막힘"}</p>
        <ul className="checks">
          {checks.map((c) => (
            <li key={c.label} className={c.ok ? "ok" : "no"}>
              <span className="mark">
                <Mark ok={c.ok} />
              </span>
              <span>
                <b>{c.label}</b>
                <small>{c.detail}</small>
              </span>
            </li>
          ))}
        </ul>
      </div>

      <div className="card">
        <p className="label">준비금 대비 발행량</p>
        <p className="big">{ratio === null ? "발행 없음" : `담보율 ${ratio}%`}</p>
        <div className="bar">
          <div className={`fill ${coverOk ? "" : "over"}`} style={{ width: `${supplyWidth}%` }} />
        </div>
        <dl className="pairs">
          <dt>보고된 준비금</dt>
          <dd>{won(d.reserve)}</dd>
          <dt>총 발행량</dt>
          <dd>{won(d.totalSupply)}</dd>
          <dt>남은 여유</dt>
          <dd>{won(reserveRoom)}</dd>
        </dl>
        <p className="note">동결된 잔고도 태우기 전까지는 발행량에 들어간다.</p>
      </div>

      <div className="card">
        <p className="label">오늘 발행 한도</p>
        <p className="big">{won(usedToday)}</p>
        <div className="bar">
          <div className="fill alt" style={{ width: `${limitWidth}%` }} />
        </div>
        <dl className="pairs">
          <dt>하루 한도</dt>
          <dd>{won(d.DAILY_ISSUE_LIMIT)}</dd>
          <dt>지금 더 찍을 수 있는 양</dt>
          <dd className="strong">{won(canIssue)}</dd>
        </dl>
        <p className="note">준비금 여유와 오늘 남은 한도 중 작은 쪽. 날짜는 UTC 자정에 바뀐다.</p>
      </div>

      <div className="card">
        <p className="label">감사인 보고</p>
        <p className="note">
          은행 잔고를 확인한 감사인만 올릴 수 있다. 보고는 24시간 동안만 유효해서 매일 다시 올려야 발행이 된다.
        </p>
        {isAuditor ? (
          <form className="row" onSubmit={report}>
            <input inputMode="numeric" placeholder="은행 잔고 (원)" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ""))} />
            <button disabled={busy || !amount}>보고하기</button>
          </form>
        ) : (
          <p className="muted">감사인 계정으로 접속하면 여기서 보고할 수 있다.</p>
        )}
      </div>
    </section>
  );
}

export default ReservePanel;
