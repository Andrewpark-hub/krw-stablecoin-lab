// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Script, console} from "forge-std/Script.sol";
import {KRWS} from "../src/KRWS.sol";
import {KRWSMultiSig} from "../src/KRWSMultiSig.sol";

/// @notice Sepolia 테스트넷에 올리는 스크립트 (7단계)
///         대표, 준법감시인, 감사인은 테스트 지갑 키로 서명하고, 리스크 담당은 본인 MetaMask 주소만 넣는다.
///         키는 .env 에 있고 git 에는 안 올라간다.
///         실행: source .env && forge script script/DeploySepolia.s.sol --rpc-url $SEPOLIA_RPC --broadcast --slow --gas-estimate-multiplier 900
///         (forge 가 잡는 가스가 Sepolia 실제 사용량보다 훨씬 작아서 9배로 잡는다. README 트러블슈팅 참고)
contract DeploySepolia is Script {
    uint256 ceoKey;
    uint256 complianceKey;
    uint256 auditorKey;
    address risk;

    KRWS krws;
    KRWSMultiSig ms;

    function run() external {
        ceoKey = vm.envUint("DEPLOYER_KEY");
        complianceKey = vm.envUint("COMPLIANCE_KEY");
        auditorKey = vm.envUint("AUDITOR_KEY");
        risk = vm.envAddress("RISK_ADDRESS");

        address[] memory signers = new address[](3);
        signers[0] = vm.addr(ceoKey); // 대표
        signers[1] = vm.addr(complianceKey); // 준법감시인
        signers[2] = risk; // 리스크 담당 (본인 MetaMask)

        vm.startBroadcast(ceoKey);
        ms = new KRWSMultiSig(signers, 2);
        krws = new KRWS(address(ms), vm.addr(auditorKey));
        vm.stopBroadcast();

        // 감사인이 은행 잔고 5억 원을 보고 (24시간 유효)
        vm.broadcast(auditorKey);
        krws.reportReserve(500_000_000);

        // 리스크 담당 지갑을 KYC 하고 1천만 원 발행 (대표가 올리고 준법감시인이 승인)
        _run(abi.encodeCall(KRWS.setKyc, (risk, true)));
        _run(abi.encodeCall(KRWS.issue, (risk, 10_000_000)));

        // 리스크 담당이 화면에서 직접 승인해 볼 제안 (대표만 승인, 7일 뒤 만료)
        vm.broadcast(ceoKey);
        ms.propose(address(krws), abi.encodeCall(KRWS.issue, (risk, 5_000_000)));

        console.log("KRWSMultiSig", address(ms));
        console.log("KRWS", address(krws));

        // 화면이 Sepolia 일 때 읽는 주소 (공개 주소라 git 에 올린다)
        string memory json = string.concat(
            "{\n",
            '  "chainId": 11155111,\n',
            '  "krws": "', vm.toString(address(krws)), '",\n',
            '  "multisig": "', vm.toString(address(ms)), '",\n',
            '  "roles": {\n',
            '    "', vm.toString(vm.addr(ceoKey)), '": "ceo",\n',
            '    "', vm.toString(vm.addr(complianceKey)), '": "compliance",\n',
            '    "', vm.toString(risk), '": "risk",\n',
            '    "', vm.toString(vm.addr(auditorKey)), '": "auditor"\n',
            "  }\n",
            "}\n"
        );
        vm.writeFile("frontend/src/sepolia.json", json);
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
