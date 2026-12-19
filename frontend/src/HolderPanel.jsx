import { useEffect, useState } from "react";
import { isAddress } from "viem";
import { KRWS_ADDRESS, krwsAbi } from "./contracts.js";
import { won } from "./format.js";

const krws = { address: KRWS_ADDRESS, abi: krwsAbi };

// 보유자 화면: 내 잔고를 보고 보내거나 상환 신청한다
function HolderPanel({ client, account, refreshKey, send, busy }) {
  const [d, setD] = useState(null);
  const [to, setTo] = useState("");
  const [amount, setAmount] = useState("");
  const [redeemAmount, setRedeemAmount] = useState("");

  useEffect(() => {
    if (!account) return;
    async function load() {
      const read = (functionName, args) => client.readContract({ ...krws, functionName, args });
      const [balance, verified, frozen, paused] = await Promise.all([
        read("balanceOf", [account]),
        read("isVerified", [account]),
        read("isFrozen", [account]),
        read("paused"),
      ]);
      setD({ balance, verified, frozen, paused });
    }
    load();
  }, [client, account, refreshKey]);

  if (!account) return <p className="card muted">지갑을 연결하면 내 잔고를 볼 수 있다.</p>;
  if (!d) return <p className="card">불러오는 중...</p>;

  // 화면에서 미리 알려 주는 것뿐이고, 실제로 막는 건 컨트랙트의 _update 다
  let blocked = "";
  if (d.paused) blocked = "긴급 정지 중이라 보내기와 상환이 막혀 있다.";
  else if (d.frozen) blocked = "이 주소는 동결돼서 보내기와 상환이 막혀 있다.";
  else if (!d.verified) blocked = "KYC 가 안 된 주소라 주고받을 수 없다.";

  async function transfer(e) {
    e.preventDefault();
    const ok = await send("보내기", krws, "transfer", [to, BigInt(amount)]);
    if (ok) {
      setTo("");
      setAmount("");
    }
  }

  async function redeem(e) {
    e.preventDefault();
    const ok = await send("상환 신청", krws, "redeem", [BigInt(redeemAmount)]);
    if (ok) setRedeemAmount("");
  }

  return (
    <section className="grid">
      <div className={`card verdict ${blocked ? "bad" : "good"}`}>
        <p className="label">내 잔고</p>
        <p className="big">{won(d.balance)}</p>
        <dl className="pairs">
          <dt>KYC</dt>
          <dd>{d.verified ? "확인됨" : "안 됨"}</dd>
          <dt>동결</dt>
          <dd>{d.frozen ? "동결됨" : "아님"}</dd>
        </dl>
        {blocked && <p className="note warn">{blocked}</p>}
      </div>

      <div className="card">
        <p className="label">보내기</p>
        <form className="stack" onSubmit={transfer}>
          <input placeholder="받는 주소 0x..." value={to} onChange={(e) => setTo(e.target.value.trim())} />
          <input inputMode="numeric" placeholder="금액 (원)" value={amount} onChange={(e) => setAmount(e.target.value.replace(/\D/g, ""))} />
          <button disabled={busy || !isAddress(to) || !amount}>보내기</button>
        </form>
        <p className="note">받는 사람도 KYC 가 돼 있어야 한다.</p>
      </div>

      <div className="card">
        <p className="label">상환 신청</p>
        <form className="stack" onSubmit={redeem}>
          <input inputMode="numeric" placeholder="금액 (원)" value={redeemAmount} onChange={(e) => setRedeemAmount(e.target.value.replace(/\D/g, ""))} />
          <button disabled={busy || !redeemAmount}>태우고 상환 신청</button>
        </form>
        <p className="note">내 KRWS 를 태우면 발행사가 이벤트를 보고 은행 계좌로 원화를 보낸다. 준비금 숫자는 감사인이 다음 보고 때 줄인다.</p>
      </div>
    </section>
  );
}

export default HolderPanel;
