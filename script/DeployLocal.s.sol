// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Script, console} from "forge-std/Script.sol";
import {KRWS} from "../src/KRWS.sol";
import {KRWSMultiSig} from "../src/KRWSMultiSig.sol";

/// @notice 내 컴퓨터 anvil 에 올리고 화면에서 볼 예시 데이터까지 넣는 스크립트 (7단계)
///         anvil 기본 계정 10개는 공개된 테스트 니모닉에서 나온다. 실제 돈이 없는 계정이라 여기서만 쓴다.
///         실행: anvil 을 켜 두고
///         forge script script/DeployLocal.s.sol --rpc-url http://127.0.0.1:8545 --broadcast
contract DeployLocal is Script {
    string constant ANVIL_MNEMONIC = "test test test test test test test test test test test junk";

    // anvil 계정 번호와 역할. 화면의 "테스트 계정" 목록도 이 순서를 따른다.
    uint256 ceoKey;
    uint256 complianceKey;
    uint256 riskKey;
    uint256 auditorKey;
    address alice;
    address bob;
    address mallory;

    KRWS krws;
    KRWSMultiSig ms;

    function run() external {
        ceoKey = vm.deriveKey(ANVIL_MNEMONIC, 0);
        complianceKey = vm.deriveKey(ANVIL_MNEMONIC, 1);
        riskKey = vm.deriveKey(ANVIL_MNEMONIC, 2);
        auditorKey = vm.deriveKey(ANVIL_MNEMONIC, 3);
        alice = vm.addr(vm.deriveKey(ANVIL_MNEMONIC, 4));
        bob = vm.addr(vm.deriveKey(ANVIL_MNEMONIC, 5));
        mallory = vm.addr(vm.deriveKey(ANVIL_MNEMONIC, 6));

        // 1. 멀티시그(3명 중 2명)와 KRWS 배포. KRWS 의 owner 는 멀티시그.
        address[] memory signers = new address[](3);
        signers[0] = vm.addr(ceoKey);
        signers[1] = vm.addr(complianceKey);
        signers[2] = vm.addr(riskKey);

        vm.startBroadcast(ceoKey);
        ms = new KRWSMultiSig(signers, 2);
        krws = new KRWS(address(ms), vm.addr(auditorKey));
        vm.stopBroadcast();

        // 2. 감사인이 은행 잔고 5억 원을 보고
        vm.broadcast(auditorKey);
        krws.reportReserve(500_000_000);

        // 3. 멀티시그로 KYC 와 발행 (대표가 올리고 준법감시인이 승인하고 실행)
        _run(abi.encodeCall(KRWS.setKyc, (alice, true)));
        _run(abi.encodeCall(KRWS.setKyc, (bob, true)));
        _run(abi.encodeCall(KRWS.setKyc, (mallory, true)));
        _run(abi.encodeCall(KRWS.issue, (alice, 30_000_000)));
        _run(abi.encodeCall(KRWS.issue, (bob, 12_000_000)));
        _run(abi.encodeCall(KRWS.issue, (mallory, 8_000_000)));

        // 4. mallory 는 수사기관 요청이 왔다고 치고 동결
        _run(abi.encodeCall(KRWS.freeze, (mallory)));

        // 5. 화면에서 승인해 볼 제안 하나를 남겨 둔다 (대표만 승인한 상태)
        vm.broadcast(ceoKey);
        ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000_000)));

        console.log("KRWSMultiSig", address(ms));
        console.log("KRWS", address(krws));

        // 화면이 읽는 주소 파일 (frontend/.env.local, gitignore 됨)
        string memory env = string.concat(
            "VITE_CHAIN=anvil\n",
            "VITE_KRWS_ADDRESS=", vm.toString(address(krws)), "\n",
            "VITE_MULTISIG_ADDRESS=", vm.toString(address(ms)), "\n"
        );
        vm.writeFile("frontend/.env.local", env);
    }

    function _run(bytes memory data) internal {
        vm.broadcast(ceoKey);
        uint256 id = ms.propose(address(krws), data);
        vm.broadcast(complianceKey);
        ms.approve(id);
        vm.broadcast(ceoKey);
        ms.execute(id);
    }
}
