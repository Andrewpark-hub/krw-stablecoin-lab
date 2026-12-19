import { http, createConfig } from "wagmi";
import { sepolia, foundry } from "wagmi/chains";
import { injected, mock } from "wagmi/connectors";
import { mnemonicToAccount } from "viem/accounts";

// 평소엔 Sepolia, 내 컴퓨터에서 anvil 로 먼저 돌려 볼 때는 .env.local 에 VITE_CHAIN=anvil
export const IS_LOCAL = import.meta.env.VITE_CHAIN === "anvil";
export const TARGET_CHAIN = IS_LOCAL ? foundry : sepolia;

// anvil 기본 계정은 공개된 테스트 니모닉에서 나온다. 배포 스크립트(script/DeployLocal.s.sol)와 같은 순서.
// 실제 돈이 없는 계정이라 로컬 화면에서만 쓴다.
const ANVIL_MNEMONIC = "test test test test test test test test test test test junk";
const ROLE_NAMES = ["대표", "준법감시인", "리스크 담당", "감사인", "alice", "bob", "mallory"];

export const TEST_ACCOUNTS = IS_LOCAL
  ? ROLE_NAMES.map((name, i) => ({ name, address: mnemonicToAccount(ANVIL_MNEMONIC, { addressIndex: i }).address }))
  : [];

// 로컬에서는 MetaMask 없이 테스트 계정으로 바로 접속할 수 있게 계정마다 mock 연결을 하나씩 만든다.
// mock 연결은 거래를 anvil 에 그대로 보내고, anvil 이 자기 계정이라 대신 서명해 준다.
const testConnectors = TEST_ACCOUNTS.map((a) => mock({ accounts: [a.address] }));

export const config = createConfig({
  chains: [TARGET_CHAIN],
  connectors: [injected(), ...testConnectors],
  transports: {
    [TARGET_CHAIN.id]: http(),
  },
});

// 주소를 보면 역할 이름을 붙여 준다 (로컬에서만)
export function roleName(address) {
  if (!address) return "";
  const found = TEST_ACCOUNTS.find((a) => a.address.toLowerCase() === address.toLowerCase());
  return found ? found.name : "";
}
