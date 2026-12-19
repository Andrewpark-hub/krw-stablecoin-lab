import { useEffect, useState } from "react";
import { isAddress } from "viem";
import { KRWS_ADDRESS, krwsAbi } from "./contracts.js";
import { TEST_ACCOUNTS, roleName } from "./wagmi.js";
import { left, short, time, won } from "./format.js";

const krws = { address: KRWS_ADDRESS, abi: krwsAbi };

// 주소 하나의 KYC, 동결, 잔고를 읽는다
async function readAccount(client, address) {
  const read = (functionName) => client.readContract({ ...krws, functionName, args: [address] });
  const [verified, frozen, frozenAt, balance] = await Promise.all([read("isVerified"), read("isFrozen"), read("frozenAt"), read("balanceOf")]);
  return { address, verified, frozen, frozenAt, balance };
}

function StatusPanel({ client, account, refreshKey, send, busy }) {
  const [g, setG] = useState(null);
  const [rows, setRows] = useState([]);
  const [query, setQuery] = useState("");
  const [found, setFound] = useState(null);

  useEffect(() => {
    async function load() {
      const names = ["paused", "pausedAt", "AUDITOR_PAUSE_MAX", "DESTROY_WAIT", "auditor"];
      const values = await Promise.all(names.map((functionName) => client.readContract({ ...krws, functionName })));
      const data = {};
      names.forEach((n, i) => (data[n] = values[i]));
      setG(data);
      // 로컬에서는 보유자 테스트 계정(alice, bob, mallory)을 표로 보여 준다
      const holders = TEST_ACCOUNTS.slice(4);
      setRows(await Promise.all(holders.map((a) => readAccount(client, a.address))));
    }
    load();
  }, [client, refreshKey]);

  // 조회한 주소도 거래가 끝나면 다시 읽는다
  useEffect(() => {
    if (found) readAccount(client, found.address).then(setFound);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [refreshKey]);

  if (!g) return <p className="card">불러오는 중...</p>;

  const now = BigInt(Math.floor(Date.now() / 1000));
  const isAuditor = account && account.toLowerCase() === g.auditor.toLowerCase();
  const issuerCanUnpauseAt = g.pausedAt + g.AUDITOR_PAUSE_MAX;

  function frozenText(r) {
    if (!r.frozen) return "정상";
    const destroyAt = r.frozenAt + g.DESTROY_WAIT;
    return now >= destroyAt ? "동결, 태우기 가능" : `동결, 태우기까지 ${left(destroyAt - now)}`;
  }

  async function lookup(e) {
    e.preventDefault();
    if (!isAddress(query)) return;
    setFound(await readAccount(client, query));
  }

  return (
    <section className="grid">
      <div className={`card verdict ${g.paused ? "bad" : "good"}`}>
        <p className="label">긴급 정지</p>
        <p className="big">{g.paused ? "정지 중" : "정상 운영"}</p>
        {g.paused ? (
          <dl className="pairs">
            <dt>정지 시각</dt>
            <dd>{time(g.pausedAt)}</dd>
            <dt>감사인</dt>
            <dd>언제든 풀 수 있음</dd>
            <dt>발행사(멀티시그)</dt>
            <dd>{now >= issuerCanUnpauseAt ? "지금 풀 수 있음" : `${left(issuerCanUnpauseAt - now)} 뒤부터`}</dd>
          </dl>
        ) : (
          <p className="note">정지되면 발행, 송금, 상환, 동결 잔고 태우기가 전부 막힌다. 감사인이나 발행사가 걸 수 있다.</p>
        )}
        {isAuditor && (
          <div className="row">
            {g.paused ? (
              <button disabled={busy} onClick={() => send("정지 풀기", krws, "unpause", [])}>
                정지 풀기
              </button>
            ) : (
              <button className="danger" disabled={busy} onClick={() => send("긴급 정지", krws, "pause", [])}>
                긴급 정지
              </button>
            )}
          </div>
        )}
      </div>

      {rows.length > 0 && (
        <div className="card wide">
          <p className="label">보유자 상태</p>
          <table className="table">
            <thead>
              <tr>
                <th>계정</th>
                <th>KYC</th>
                <th>동결</th>
                <th className="num">잔고</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr key={r.address}>
                  <td>
                    <b>{roleName(r.address)}</b> <code>{short(r.address)}</code>
                  </td>
                  <td>{r.verified ? "확인됨" : "안 됨"}</td>
                  <td className={r.frozen ? "warn" : ""}>{frozenText(r)}</td>
                  <td className="num">{won(r.balance)}</td>
                </tr>
              ))}
            </tbody>
          </table>
          <p className="note">동결은 멀티시그 제안으로만 걸고 풀 수 있다. 동결하고 7일이 지나야 잔고를 태울 수 있다.</p>
        </div>
      )}

      <div className="card">
        <p className="label">주소 조회</p>
        <form className="row" onSubmit={lookup}>
          <input placeholder="0x..." value={query} onChange={(e) => setQuery(e.target.value.trim())} />
          <button disabled={!isAddress(query)}>조회</button>
        </form>
        {found && (
          <dl className="pairs">
            <dt>주소</dt>
            <dd>
              <code>{short(found.address)}</code> {roleName(found.address)}
            </dd>
            <dt>KYC</dt>
            <dd>{found.verified ? "확인됨" : "안 됨"}</dd>
            <dt>동결</dt>
            <dd>{frozenText(found)}</dd>
            {found.frozen && (
              <>
                <dt>동결 시각</dt>
                <dd>{time(found.frozenAt)}</dd>
              </>
            )}
            <dt>잔고</dt>
            <dd>{won(found.balance)}</dd>
          </dl>
        )}
      </div>
    </section>
  );
}

export default StatusPanel;
