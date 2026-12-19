import { http, createConfig } from "wagmi";
import { sepolia, foundry } from "wagmi/chains";
import { injected, mock } from "wagmi/connectors";
import { mnemonicToAccount } from "viem/accounts";
import deployed from "./sepolia.json";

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
    // Sepolia 는 공개 RPC 를 쓴다. 다른 걸 쓰려면 VITE_SEPOLIA_RPC
    [TARGET_CHAIN.id]: IS_LOCAL ? http() : http(import.meta.env.VITE_SEPOLIA_RPC || "https://ethereum-sepolia-rpc.publicnode.com"),
  },
});

// Sepolia 주소의 역할 (sepolia.json 은 ASCII 라 여기서 한글로 바꾼다)
const SEPOLIA_ROLE_NAMES = { ceo: "대표", compliance: "준법감시인", risk: "리스크 담당", auditor: "감사인" };

// 주소를 보면 역할 이름을 붙여 준다
export function roleName(address) {
  if (!address) return "";
  if (IS_LOCAL) {
    const found = TEST_ACCOUNTS.find((a) => a.address.toLowerCase() === address.toLowerCase());
    return found ? found.name : "";
  }
  const key = Object.keys(deployed.roles).find((a) => a.toLowerCase() === address.toLowerCase());
  return key ? SEPOLIA_ROLE_NAMES[deployed.roles[key]] : "";
}
