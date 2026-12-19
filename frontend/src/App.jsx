import { useState } from "react";
import { useAccount, useConnect, useDisconnect, usePublicClient, useWriteContract } from "wagmi";
import { KRWS_ADDRESS, MULTISIG_ADDRESS } from "./contracts.js";
import { IS_LOCAL, TARGET_CHAIN, TEST_ACCOUNTS, roleName } from "./wagmi.js";
import { reason, short } from "./format.js";
import ReservePanel from "./ReservePanel.jsx";
import MultisigPanel from "./MultisigPanel.jsx";
import StatusPanel from "./StatusPanel.jsx";
import HolderPanel from "./HolderPanel.jsx";

const TABS = [
  { id: "reserve", label: "지급준비 검증" },
  { id: "multisig", label: "멀티시그 승인" },
  { id: "status", label: "동결과 정지" },
  { id: "holder", label: "내 지갑" },
];

function App() {
  const { address, isConnected, chainId } = useAccount();
  const { connect, connectors } = useConnect();
  const { disconnect } = useDisconnect();
  const client = usePublicClient({ chainId: TARGET_CHAIN.id });
  const { writeContractAsync } = useWriteContract();

  const [tab, setTab] = useState("reserve");
  // 거래가 끝날 때마다 1씩 올려서 각 화면이 다시 읽게 한다
  const [refreshKey, setRefreshKey] = useState(0);
  const [msg, setMsg] = useState(null);
  const [busy, setBusy] = useState(false);

  const hasAddress = KRWS_ADDRESS?.length === 42 && MULTISIG_ADDRESS?.length === 42;
  const rightChain = chainId === TARGET_CHAIN.id;

  // 모든 쓰기 거래는 여기를 거친다: 보내고 → 블록에 들어갈 때까지 기다리고 → 화면 새로고침
  async function send(label, contract, functionName, args) {
    setBusy(true);
    setMsg({ type: "info", text: `${label} 보내는 중...` });
    try {
      // 보내기 전에 한 번 돌려 본다. 막히면 여기서 FROZEN 같은 이유가 나오고 거래는 안 나간다.
      await client.simulateContract({ ...contract, functionName, args, account: address });
      const hash = await writeContractAsync({ ...contract, functionName, args, chainId: TARGET_CHAIN.id });
      const receipt = await client.waitForTransactionReceipt({ hash });
      if (receipt.status !== "success") throw new Error("거래 실패");
      setMsg({ type: "ok", text: `${label} 완료` });
      setRefreshKey((k) => k + 1);
      return true;
    } catch (e) {
      setMsg({ type: "error", text: `${label} 막힘: ${reason(e)}` });
      return false;
    } finally {
      setBusy(false);
    }
  }

  function connectAs(index) {
    // injected() 가 0번이라 테스트 계정은 1번부터
    connect({ connector: connectors[index + 1] });
  }

  if (!hasAddress) {
    return (
      <main className="page">
        <h1>KRWS</h1>
        <p className="card">
          컨트랙트 주소가 없습니다. anvil 을 켜고 <code>forge script script/DeployLocal.s.sol --rpc-url http://127.0.0.1:8545 --broadcast</code> 를 먼저 실행하세요.
        </p>
      </main>
    );
  }

  const shared = { client, account: address, refreshKey, send, busy };

  return (
    <main className="page">
      <header className="top">
        <div>
          <p className="eyebrow">원화 스테이블코인 학습 레포 7단계</p>
          <h1>KRWS 대시보드</h1>
          <p className="chain">
            {TARGET_CHAIN.name} 네트워크, KRWS <code>{short(KRWS_ADDRESS)}</code>, 멀티시그 <code>{short(MULTISIG_ADDRESS)}</code>
          </p>
        </div>

        <div className="wallet">
          {isConnected ? (
            <>
              <span className="who">
                {roleName(address) && <b>{roleName(address)}</b>} <code>{short(address)}</code>
                {!rightChain && <em className="warn"> 네트워크가 다름</em>}
              </span>
              <button className="ghost" onClick={() => disconnect()}>
                연결 끊기
              </button>
            </>
          ) : IS_LOCAL ? (
            <label className="pick">
              테스트 계정으로 접속
              <select defaultValue="" onChange={(e) => e.target.value !== "" && connectAs(Number(e.target.value))}>
                <option value="" disabled>
                  계정 고르기
                </option>
                {TEST_ACCOUNTS.map((a, i) => (
                  <option key={a.address} value={i}>
                    {a.name} ({short(a.address)})
                  </option>
                ))}
              </select>
            </label>
          ) : (
            <button onClick={() => connect({ connector: connectors[0] })}>MetaMask 연결</button>
          )}
        </div>
      </header>

      <nav className="tabs">
        {TABS.map((t) => (
          <button key={t.id} className={tab === t.id ? "tab on" : "tab"} onClick={() => setTab(t.id)}>
            {t.label}
          </button>
        ))}
      </nav>

      {msg && <p className={`msg ${msg.type}`}>{msg.text}</p>}

      {tab === "reserve" && <ReservePanel {...shared} />}
      {tab === "multisig" && <MultisigPanel {...shared} />}
      {tab === "status" && <StatusPanel {...shared} />}
      {tab === "holder" && <HolderPanel {...shared} />}

      <footer className="foot">학습용 레포입니다. 실제 서비스에 쓰면 안 됩니다.</footer>
    </main>
  );
}

export default App;
