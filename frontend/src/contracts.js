import { parseAbi } from "viem";
import { IS_LOCAL } from "./wagmi.js";
import deployed from "./sepolia.json";

// 화면에서 쓰는 함수만 적었다 (전체 ABI 는 forge build 하면 out/ 에 있음)
export const krwsAbi = parseAbi([
  "function totalSupply() view returns (uint256)",
  "function balanceOf(address) view returns (uint256)",
  "function owner() view returns (address)",
  "function auditor() view returns (address)",
  "function reserve() view returns (uint256)",
  "function reserveUpdatedAt() view returns (uint256)",
  "function REPORT_VALID_FOR() view returns (uint256)",
  "function DAILY_ISSUE_LIMIT() view returns (uint256)",
  "function issuedDay() view returns (uint256)",
  "function issuedToday() view returns (uint256)",
  "function paused() view returns (bool)",
  "function pausedAt() view returns (uint256)",
  "function AUDITOR_PAUSE_MAX() view returns (uint256)",
  "function DESTROY_WAIT() view returns (uint256)",
  "function redeemCount() view returns (uint256)",
  "function isVerified(address) view returns (bool)",
  "function isFrozen(address) view returns (bool)",
  "function frozenAt(address) view returns (uint256)",
  // 쓰기 (owner 가 멀티시그라서 아래 다섯 개는 멀티시그 제안으로만 실행된다)
  "function issue(address to, uint256 amount)",
  "function setKyc(address account, bool verified)",
  "function freeze(address account)",
  "function unfreeze(address account)",
  "function destroyFrozenFunds(address account)",
  "function unpause()",
  // 감사인, 보유자가 직접 부르는 것
  "function reportReserve(uint256 amount)",
  "function pause()",
  "function transfer(address to, uint256 amount) returns (bool)",
  "function redeem(uint256 amount)",
]);

export const multisigAbi = parseAbi([
  "function signers(uint256) view returns (address)",
  "function signerCount() view returns (uint256)",
  "function required() view returns (uint256)",
  "function isSigner(address) view returns (bool)",
  "function proposalCount() view returns (uint256)",
  "function proposals(uint256) view returns (address target, bytes data, bool executed, uint256 createdAt)",
  "function approved(uint256, address) view returns (bool)",
  "function approvalCount(uint256) view returns (uint256)",
  "function PROPOSAL_LIFETIME() view returns (uint256)",
  "function propose(address target, bytes data) returns (uint256)",
  "function approve(uint256 id)",
  "function execute(uint256 id)",
  "function replaceSigner(address oldSigner, address newSigner)",
]);

// 로컬은 배포 스크립트가 쓴 .env.local, Sepolia 는 script/DeploySepolia.s.sol 이 쓴 sepolia.json
export const KRWS_ADDRESS = IS_LOCAL ? import.meta.env.VITE_KRWS_ADDRESS : deployed.krws;
export const MULTISIG_ADDRESS = IS_LOCAL ? import.meta.env.VITE_MULTISIG_ADDRESS : deployed.multisig;
