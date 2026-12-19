import { useEffect, useState } from "react";
import { decodeFunctionData, encodeFunctionData, isAddress } from "viem";
import { KRWS_ADDRESS, MULTISIG_ADDRESS, krwsAbi, multisigAbi } from "./contracts.js";
import { roleName } from "./wagmi.js";
import { left, short, time, won } from "./format.js";
import Mark from "./Mark.jsx";

const ms = { address: MULTISIG_ADDRESS, abi: multisigAbi };

// 제안으로 올릴 수 있는 일. target 이 KRWS 인지 멀티시그 자신인지도 같이 적었다.
const ACTIONS = {
  issue: { label: "발행", target: "krws" },
  setKyc: { label: "KYC 승인/취소", target: "krws" },
  freeze: { label: "동결", target: "krws" },
  unfreeze: { label: "동결 풀기", target: "krws" },
  destroyFrozenFunds: { label: "동결 잔고 태우기", target: "krws" },
  unpause: { label: "정지 풀기 (정지 3일 뒤)", target: "krws" },
  replaceSigner: { label: "서명자 바꾸기", target: "ms" },
};

function who(addr) {
  const name = roleName(addr);
  return name ? `${name} (${short(addr)})` : short(addr);
}

// 제안에 담긴 data 를 풀어서 사람이 읽는 글로 바꾼다
function describe(target, data) {
  try {
    const isMs = target.toLowerCase() === MULTISIG_ADDRESS.toLowerCase();
    const { functionName, args } = decodeFunctionData({ abi: isMs ? multisigAbi : krwsAbi, data });
    switch (functionName) {
      case "issue":
        return `발행: ${who(args[0])} 에게 ${won(args[1])}`;
      case "setKyc":
        return `KYC ${args[1] ? "승인" : "취소"}: ${who(args[0])}`;
      case "freeze":
        return `동결: ${who(args[0])}`;
      case "unfreeze":
        return `동결 풀기: ${who(args[0])}`;
      case "destroyFrozenFunds":
        return `동결 잔고 태우기: ${who(args[0])}`;
      case "unpause":
        return "정지 풀기";
      case "replaceSigner":
        return `서명자 바꾸기: ${who(args[0])} → ${who(args[1])}`;
      default:
        return functionName;
    }
  } catch {
    return "알 수 없는 호출";
  }
}

function MultisigPanel({ client, account, refreshKey, send, busy }) {
  const [d, setD] = useState(null);
  const [action, setAction] = useState("issue");
  const [addr, setAddr] = useState("");
  const [amount, setAmount] = useState("");
  const [kyc, setKyc] = useState(true);
  const [oldSigner, setOldSigner] = useState("");

  useEffect(() => {
    async function load() {
      const read = (functionName, args) => client.readContract({ ...ms, functionName, args });
      const [count, required, lifetime, n] = await Promise.all([read("signerCount"), read("required"), read("PROPOSAL_LIFETIME"), read("proposalCount")]);

      const signers = [];
      for (let i = 0n; i < count; i++) signers.push(await read("signers", [i]));

      // 최근 것부터 20개만 (학습용이라 그 이상은 안 봄)
      const proposals = [];
      for (let id = n - 1n; id >= 0n && proposals.length < 20; id--) {
        const [target, data, executed, createdAt] = await read("proposals", [id]);
        const approvedBy = await Promise.all(signers.map((s) => read("approved", [id, s])));
        proposals.push({ id, target, data, executed, createdAt, approvedBy, approvals: approvedBy.filter(Boolean).length });
      }
      setD({ signers, required, lifetime, proposals });
    }
    load();
  }, [client, refreshKey]);

  if (!d) return <p className="card">불러오는 중…</p>;

  const now = BigInt(Math.floor(Date.now() / 1000));
  const me = account?.toLowerCase();
  const iAmSigner = d.signers.some((s) => s.toLowerCase() === me);

  function buildCall() {
    const a = ACTIONS[action];
    let args;
    if (action === "issue") args = [addr, BigInt(amount || 0)];
    else if (action === "setKyc") args = [addr, kyc];
    else if (action === "unpause") args = [];
    else if (action === "replaceSigner") args = [oldSigner, addr];
    else args = [addr];
    const abi = a.target === "ms" ? multisigAbi : krwsAbi;
    const target = a.target === "ms" ? MULTISIG_ADDRESS : KRWS_ADDRESS;
    return { target, data: encodeFunctionData({ abi, functionName: action, args }) };
  }

  const needsAddr = action !== "unpause";
  const formOk =
    (!needsAddr || isAddress(addr)) && (action !== "issue" || Number(amount) > 0) && (action !== "replaceSigner" || oldSigner !== "");

  async function propose(e) {
    e.preventDefault();
    const { target, data } = buildCall();
    const ok = await send("제안 올리기", ms, "propose", [target, data]);
    if (ok) {
      setAddr("");
      setAmount("");
    }
  }

  return (
    <section className="grid">
      <div className="card">
        <p className="label">서명자</p>
        <p className="big">
          {d.signers.length}명 중 {String(d.required)}명 승인
        </p>
        <ul className="signers">
          {d.signers.map((s) => (
            <li key={s} className={s.toLowerCase() === me ? "me" : ""}>
              {who(s)}
              {s.toLowerCase() === me && <span className="tag">나</span>}
            </li>
          ))}
        </ul>
        <p className="note">KRWS 의 발행사(owner)는 사람 지갑이 아니라 이 멀티시그다. 제안은 올린 뒤 {left(d.lifetime)} 안에 승인하고 실행해야 한다.</p>
      </div>

      <div className="card wide">
        <p className="label">제안 목록</p>
        {d.proposals.length === 0 && <p className="muted">아직 제안이 없다.</p>}
        <ul className="proposals">
          {d.proposals.map((p) => {
            const expiresAt = p.createdAt + d.lifetime;
            const expired = now > expiresAt;
            const ready = p.approvals >= Number(d.required);
            const myIndex = d.signers.findIndex((s) => s.toLowerCase() === me);
            const iApproved = myIndex >= 0 && p.approvedBy[myIndex];
            let state = { text: `승인 ${p.approvals}/${d.required}`, cls: "wait" };
            if (p.executed) state = { text: "실행됨", cls: "done" };
            else if (expired) state = { text: "만료", cls: "dead" };
            else if (ready) state = { text: "실행 가능", cls: "ready" };

            return (
              <li key={String(p.id)} className="proposal">
                <div className="ptop">
                  <span className="pid">#{String(p.id)}</span>
                  <span className="pdesc">{describe(p.target, p.data)}</span>
                  <span className={`badge ${state.cls}`}>{state.text}</span>
                </div>
                <div className="pmeta">
                  <span>올림 {time(p.createdAt)}</span>
                  {!p.executed && <span>{expired ? "만료됨" : `만료까지 ${left(expiresAt - now)}`}</span>}
                </div>
                <div className="chips">
                  {d.signers.map((s, i) => (
                    <span key={s} className={p.approvedBy[i] ? "chip yes" : "chip"}>
                      {p.approvedBy[i] && <Mark ok size={10} />}
                      {roleName(s) || short(s)}
                    </span>
                  ))}
                </div>
                {iAmSigner && !p.executed && !expired && (
                  <div className="row">
                    {!iApproved && (
                      <button disabled={busy} onClick={() => send(`#${p.id} 승인`, ms, "approve", [p.id])}>
                        승인
                      </button>
                    )}
                    {ready && (
                      <button disabled={busy} onClick={() => send(`#${p.id} 실행`, ms, "execute", [p.id])}>
                        실행
                      </button>
                    )}
                  </div>
                )}
              </li>
            );
          })}
        </ul>
      </div>

      <div className="card">
        <p className="label">새 제안 올리기</p>
        {iAmSigner ? (
          <form className="stack" onSubmit={propose}>
            <select value={action} onChange={(e) => setAction(e.target.value)}>
              {Object.entries(ACTIONS).map(([key, a]) => (
                <option key={key} value={key}>
                  {a.label}
                </option>
              ))}
            </select>
            {action === "replaceSigner" && (
              <select value={oldSigner} onChange={(e) => setOldSigner(e.target.value)}>
                <option value="">내보낼 서명자</option>
                {d.signers.map((s) => (
                  <option key={s} value={s}>
                    {who(s)}
                  </option>
                ))}
              </select>
            )}
            {needsAddr && (
              <input placeholder={action === "replaceSigner" ? "새 서명자 주소 0x…" : "대상 주소 0x…"} value={addr} onChange={(e) => setAddr(e.target.value.trim())} />
            )}
            {action === "issue" && (
              <input inputMode="numeric" placeholder="금액 (원)" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ""))} />
            )}
            {action === "setKyc" && (
              <select value={kyc ? "1" : "0"} onChange={(e) => setKyc(e.target.value === "1")}>
                <option value="1">승인</option>
                <option value="0">취소</option>
              </select>
            )}
            <button disabled={busy || !formOk}>올리기 (내 승인 1개 포함)</button>
          </form>
        ) : (
          <p className="muted">서명자(대표, 준법감시인, 리스크 담당) 계정으로 접속하면 제안을 올리고 승인할 수 있다.</p>
        )}
      </div>
    </section>
  );
}

export default MultisigPanel;
