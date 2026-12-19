// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts@5.1.0/access/Ownable.sol";
import {KRWS} from "../src/KRWS.sol";
import {KRWSMultiSig} from "../src/KRWSMultiSig.sol";
import {NaiveMultiSig} from "./naive/NaiveMultiSig.sol";
import {NaiveReplaceMultiSig} from "./naive/NaiveReplaceMultiSig.sol";

contract MultiSigTest is Test {
    KRWS krws;
    KRWSMultiSig ms;

    // 발행사 안에서 키를 나눠 갖는 세 사람
    address ceo = makeAddr("ceo"); // 대표
    address compliance = makeAddr("compliance"); // 준법감시인
    address risk = makeAddr("risk"); // 리스크 담당
    address auditor = makeAddr("auditor");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");

    address[] signers;

    function setUp() public {
        signers = [ceo, compliance, risk];
        ms = new KRWSMultiSig(signers, 2);
        // KRWS 의 owner(발행사)를 사람 지갑이 아니라 멀티시그로 둔다
        krws = new KRWS(address(ms), auditor);

        vm.warp(1_763_078_400);
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);

        _run(abi.encodeCall(KRWS.setKyc, (alice, true)));
        _run(abi.encodeCall(KRWS.setKyc, (bob, true)));
        _run(abi.encodeCall(KRWS.issue, (alice, 10_000)));
    }

    // 대표가 올리고 준법감시인이 승인하고 대표가 실행한다
    function _run(bytes memory data) internal returns (uint256 id) {
        vm.prank(ceo);
        id = ms.propose(address(krws), data);
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(ceo);
        ms.execute(id);
    }

    // 서명자 바꾸기 제안. target 이 KRWS 가 아니라 멀티시그 자신이다.
    function _replace(address oldSigner, address newSigner) internal returns (uint256 id) {
        bytes memory data = abi.encodeCall(KRWSMultiSig.replaceSigner, (oldSigner, newSigner));
        vm.prank(ceo);
        id = ms.propose(address(ms), data);
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(ceo);
        ms.execute(id);
    }

    function _executed(uint256 id) internal view returns (bool done) {
        (,, done,) = ms.proposals(id);
    }

    // --- 처음 만든 버전 ---

    function test_Exploit_OneKeyApprovesTwice() public {
        NaiveMultiSig naive = new NaiveMultiSig(signers, 2);
        KRWS k = new KRWS(address(naive), auditor);
        vm.prank(auditor);
        k.reportReserve(1_000_000_000);

        // 대표 키를 훔친 사람 혼자 올리고, 두 번 승인하고, 실행한다
        vm.startPrank(ceo);
        uint256 id = naive.propose(address(k), abi.encodeCall(KRWS.setKyc, (ceo, true)));
        naive.approve(id);
        naive.approve(id);
        naive.execute(id);

        id = naive.propose(address(k), abi.encodeCall(KRWS.issue, (ceo, 100_000_000)));
        naive.approve(id);
        naive.approve(id);
        naive.execute(id);
        vm.stopPrank();

        // 3명 중 2명이 필요하다고 해 놓고 한 명이 하루 한도 1억을 다 찍었다
        assertEq(k.balanceOf(ceo), 100_000_000, "one key did it alone");
    }

    function test_Exploit_RemovedSignerApprovalStillCounts() public {
        NaiveReplaceMultiSig naive = new NaiveReplaceMultiSig(signers, 2);
        KRWS k = new KRWS(address(naive), auditor);
        vm.prank(auditor);
        k.reportReserve(1_000_000_000);
        address newRisk = makeAddr("newRisk");

        // 퇴사를 앞둔 리스크 담당이 대표에게 1억 발행 제안을 올려 둔다 (승인 1)
        vm.prank(risk);
        uint256 bad = naive.propose(address(k), abi.encodeCall(KRWS.issue, (ceo, 100_000_000)));

        // KYC 는 정상적으로 두 명이 처리
        vm.prank(ceo);
        uint256 id = naive.propose(address(k), abi.encodeCall(KRWS.setKyc, (ceo, true)));
        vm.prank(compliance);
        naive.approve(id);
        vm.prank(ceo);
        naive.execute(id);

        // 리스크 담당을 새 사람으로 바꾼다 (대표 + 준법감시인 승인)
        vm.prank(ceo);
        id = naive.propose(address(naive), abi.encodeCall(NaiveReplaceMultiSig.replaceSigner, (risk, newRisk)));
        vm.prank(compliance);
        naive.approve(id);
        vm.prank(ceo);
        naive.execute(id);

        // 이제 현직 서명자는 대표 한 명만 찬성했는데, 나간 사람 승인이 숫자에 남아 있어서 실행된다
        vm.prank(ceo);
        naive.approve(bad);
        vm.prank(ceo);
        naive.execute(bad);
        assertEq(k.balanceOf(ceo), 100_000_000, "one current signer + one removed signer");
    }

    // --- 고친 버전 ---

    function test_Fix_SameSignerCannotApproveTwice() public {
        vm.startPrank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (ceo, 100_000_000)));

        // 올릴 때 이미 승인한 걸로 쳤으니 또 승인하면 막힌다
        vm.expectRevert(bytes("ALREADY_APPROVED"));
        ms.approve(id);

        vm.expectRevert(bytes("NOT_ENOUGH_APPROVALS"));
        ms.execute(id);
        vm.stopPrank();

        assertEq(krws.balanceOf(ceo), 0, "nothing issued");
    }

    function test_Fix_StolenKeyCannotCallDirectly() public {
        // owner 가 멀티시그라서 서명자 지갑으로 KRWS 를 바로 부르면 막힌다
        vm.prank(ceo);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, ceo));
        krws.issue(alice, 1);
    }

    function test_Fix_TwoSignersCanIssue() public {
        uint256 id = _run(abi.encodeCall(KRWS.issue, (bob, 5_000)));

        assertEq(krws.balanceOf(bob), 5_000, "issued with two approvals");
        assertEq(ms.approvalCount(id), 2, "two approvals");
        assertTrue(_executed(id), "marked executed");
    }

    function test_Fix_CannotExecuteTwice() public {
        uint256 id = _run(abi.encodeCall(KRWS.issue, (bob, 5_000)));

        // 같은 제안을 다시 실행해서 또 찍을 수 없다
        vm.prank(risk);
        vm.expectRevert(bytes("ALREADY_EXECUTED"));
        ms.execute(id);
        assertEq(krws.balanceOf(bob), 5_000, "issued once");
    }

    function test_Fix_OutsiderCannotUse() public {
        vm.prank(alice);
        vm.expectRevert(bytes("NOT_SIGNER"));
        ms.propose(address(krws), abi.encodeCall(KRWS.issue, (alice, 1)));

        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (alice, 1)));

        vm.prank(alice);
        vm.expectRevert(bytes("NOT_SIGNER"));
        ms.approve(id);

        vm.prank(compliance);
        ms.approve(id);
        vm.prank(alice);
        vm.expectRevert(bytes("NOT_SIGNER"));
        ms.execute(id);
    }

    function test_Fix_FreezeNeedsTwoSigners() public {
        // 4단계에서는 발행사 혼자 동결을 정했다. 이제 대표 혼자서는 못 한다.
        vm.startPrank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.freeze, (alice)));
        vm.expectRevert(bytes("NOT_ENOUGH_APPROVALS"));
        ms.execute(id);
        vm.stopPrank();
        assertFalse(krws.isFrozen(alice), "not frozen by one");

        // 준법감시인이 확인하고 승인하면 된다
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(compliance);
        ms.execute(id);
        assertTrue(krws.isFrozen(alice), "frozen by two");
    }

    function test_Fix_FailedCallRollsBack() public {
        // 하루 한도를 넘는 발행은 둘이 승인해도 KRWS 에서 막힌다
        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 100_000_000)));
        vm.prank(compliance);
        ms.approve(id);

        vm.prank(ceo);
        vm.expectRevert(bytes("CALL_FAILED"));
        ms.execute(id);

        // 실패하면 실행됨 표시도 같이 되돌아간다
        assertFalse(_executed(id), "not marked executed");
        assertEq(krws.balanceOf(bob), 0, "nothing issued");
    }

    function test_Fix_MultisigUnpausesAfterAuditorStuck() public {
        // 5단계에서는 감사인이 멈추고 안 풀면 영원히 멈춰 있었다
        vm.prank(auditor);
        krws.pause();

        // 3일이 안 됐으면 둘이 승인해도 못 푼다
        vm.warp(block.timestamp + 3 days - 1);
        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.unpause, ()));
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(ceo);
        vm.expectRevert(bytes("CALL_FAILED"));
        ms.execute(id);

        // 3일이 되면 풀 수 있다. 발행사(멀티시그)만이고 다른 사람은 여전히 못 푼다.
        vm.warp(block.timestamp + 1);
        vm.prank(alice);
        vm.expectRevert(bytes("ONLY_AUDITOR"));
        krws.unpause();
        vm.prank(ceo);
        ms.execute(id);
        assertFalse(krws.paused(), "unpaused by multisig");
    }

    function test_Fix_DestroyBlockedWhilePaused() public {
        _run(abi.encodeCall(KRWS.freeze, (alice)));
        vm.warp(block.timestamp + 7 days);

        // 정지 중에는 7일이 지났어도 못 태운다 (5단계에서는 태울 수 있었다)
        vm.prank(auditor);
        krws.pause();
        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.destroyFrozenFunds, (alice)));
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(ceo);
        vm.expectRevert(bytes("CALL_FAILED"));
        ms.execute(id);

        // 감사인이 풀면 태울 수 있다
        vm.prank(auditor);
        krws.unpause();
        vm.prank(ceo);
        ms.execute(id);
        assertEq(krws.balanceOf(alice), 0, "destroyed after unpause");
    }

    // 1명이면 멀티시그가 아니다
    function test_Constructor_RequiredTooSmall() public {
        vm.expectRevert(bytes("BAD_REQUIRED"));
        new KRWSMultiSig(signers, 1);
    }

    // 서명자보다 많이 필요하면 영원히 실행이 안 된다
    function test_Constructor_RequiredTooBig() public {
        vm.expectRevert(bytes("BAD_REQUIRED"));
        new KRWSMultiSig(signers, 4);
    }

    // 같은 사람을 두 번 넣으면 한 사람이 두 표를 갖는다
    function test_Constructor_DuplicateSigner() public {
        address[] memory dup = new address[](3);
        dup[0] = ceo;
        dup[1] = ceo;
        dup[2] = risk;
        vm.expectRevert(bytes("BAD_SIGNER"));
        new KRWSMultiSig(dup, 2);
    }

    function test_Constructor_ZeroSigner() public {
        address[] memory zero = new address[](2);
        zero[0] = ceo;
        vm.expectRevert(bytes("BAD_SIGNER"));
        new KRWSMultiSig(zero, 2);
    }

    function test_NoProposalReverts() public {
        vm.startPrank(ceo);
        vm.expectRevert(bytes("NO_PROPOSAL"));
        ms.approve(99);
        vm.expectRevert(bytes("NO_PROPOSAL"));
        ms.execute(99);
        vm.stopPrank();
    }

    function test_Fix_ProposalExpiresAfterSevenDays() public {
        // 같은 시각에 제안 두 개를 올린다
        vm.startPrank(ceo);
        uint256 onTime = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000)));
        uint256 late = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000)));
        vm.stopPrank();

        // 7일째 되는 순간까지는 승인도 실행도 된다 (준비금 보고는 하루짜리라 다시 받는다)
        vm.warp(block.timestamp + 7 days);
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);
        vm.startPrank(compliance);
        ms.approve(onTime);
        ms.approve(late);
        ms.execute(onTime);
        vm.stopPrank();
        assertEq(krws.balanceOf(bob), 5_000, "executed on the last second");

        // 1초만 지나도 실행이 막힌다. 승인이 다 모여 있어도 마찬가지다.
        vm.warp(block.timestamp + 1);
        vm.prank(compliance);
        vm.expectRevert(bytes("EXPIRED"));
        ms.execute(late);

        // 늦게 승인하는 것도 막힌다
        vm.prank(risk);
        vm.expectRevert(bytes("EXPIRED"));
        ms.approve(late);
        assertEq(krws.balanceOf(bob), 5_000, "expired proposal did nothing");
    }

    function test_Fix_OldProposalCannotRun() public {
        // 6단계 한계였던 것: 대표가 올리고 잊어버린 발행 제안을 반년 뒤에 승인
        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000)));

        vm.warp(block.timestamp + 180 days);
        vm.prank(compliance);
        vm.expectRevert(bytes("EXPIRED"));
        ms.approve(id);

        // 정말 필요하면 새로 올려서 다시 승인받는다
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);
        _run(abi.encodeCall(KRWS.issue, (bob, 5_000)));
        assertEq(krws.balanceOf(bob), 5_000, "new proposal works");
    }

    function test_Fix_ReplaceSignerWithTwoApprovals() public {
        address newRisk = makeAddr("newRisk");
        vm.prank(ceo);
        uint256 rid = ms.propose(address(ms), abi.encodeCall(KRWSMultiSig.replaceSigner, (risk, newRisk)));
        vm.prank(compliance);
        ms.approve(rid);
        vm.expectEmit(true, true, false, false, address(ms));
        emit KRWSMultiSig.SignerReplaced(risk, newRisk);
        vm.prank(ceo);
        ms.execute(rid);

        assertFalse(ms.isSigner(risk), "old signer out");
        assertTrue(ms.isSigner(newRisk), "new signer in");
        assertEq(ms.signers(2), newRisk, "same slot in list");
        assertEq(ms.signerCount(), 3, "still three signers");

        // 나간 사람은 아무것도 못 하고, 새 사람은 승인할 수 있다
        vm.prank(risk);
        vm.expectRevert(bytes("NOT_SIGNER"));
        ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 1)));

        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000)));
        vm.prank(newRisk);
        ms.approve(id);
        vm.prank(newRisk);
        ms.execute(id);
        assertEq(krws.balanceOf(bob), 5_000, "new signer counted");
    }

    function test_Fix_ReplaceSignerOnlyThroughMultisig() public {
        // 서명자가 직접 부르면 막힌다. 키 하나로 다른 사람을 내보낼 수 없다.
        vm.prank(ceo);
        vm.expectRevert(bytes("ONLY_MULTISIG"));
        ms.replaceSigner(risk, ceo);

        // 혼자 올리기만 해서는 실행이 안 된다
        vm.startPrank(ceo);
        uint256 id = ms.propose(address(ms), abi.encodeCall(KRWSMultiSig.replaceSigner, (risk, makeAddr("x"))));
        vm.expectRevert(bytes("NOT_ENOUGH_APPROVALS"));
        ms.execute(id);
        vm.stopPrank();
        assertTrue(ms.isSigner(risk), "risk still signer");
    }

    function test_Fix_RemovedSignerApprovalDoesNotCount() public {
        address newRisk = makeAddr("newRisk");

        // 나쁜 버전과 같은 순서: 리스크 담당이 1억 제안을 올리고 바뀐다
        vm.prank(risk);
        uint256 bad = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (ceo, 100_000_000)));
        _replace(risk, newRisk);

        // 대표가 승인해도 지금 서명자 중 찬성은 대표 한 명뿐이다
        vm.prank(ceo);
        ms.approve(bad);
        assertEq(ms.approvalCount(bad), 1, "removed signer not counted");
        vm.prank(ceo);
        vm.expectRevert(bytes("NOT_ENOUGH_APPROVALS"));
        ms.execute(bad);
        assertEq(krws.balanceOf(ceo), 0, "nothing issued");
    }

    function test_Fix_ReplaceSignerBadInput() public {
        // 서명자가 아닌 사람을 바꾸려 하거나, 0 주소나 이미 서명자인 사람을 넣으면 실행이 실패한다
        bytes[3] memory bad = [
            abi.encodeCall(KRWSMultiSig.replaceSigner, (alice, bob)),
            abi.encodeCall(KRWSMultiSig.replaceSigner, (risk, address(0))),
            abi.encodeCall(KRWSMultiSig.replaceSigner, (risk, ceo))
        ];
        for (uint256 i = 0; i < 3; i++) {
            vm.prank(ceo);
            uint256 id = ms.propose(address(ms), bad[i]);
            vm.prank(compliance);
            ms.approve(id);
            vm.prank(ceo);
            vm.expectRevert(bytes("CALL_FAILED"));
            ms.execute(id);
        }
        assertTrue(ms.isSigner(risk), "nothing changed");
    }

    // --- 아직 못 고친 것 ---

    function test_Limit_TwoSignersCanCollude() public {
        // 대표와 준법감시인이 짜면 아무 문제 없는 alice 를 동결하고 7일 뒤 지울 수 있다
        _run(abi.encodeCall(KRWS.freeze, (alice)));
        vm.warp(block.timestamp + 7 days);
        _run(abi.encodeCall(KRWS.destroyFrozenFunds, (alice)));

        assertEq(krws.balanceOf(alice), 0, "two signers erased alice");
    }

    function test_Limit_TwoSignersCanKickOutThird() public {
        // 대표와 준법감시인이 짜면 반대하는 리스크 담당을 자기 사람으로 바꿀 수 있다
        address friend = makeAddr("friend");
        _replace(risk, friend);
        assertTrue(ms.isSigner(friend), "two signers replaced the third");
    }

    function test_Limit_SingleKeyOwnerUnpauses() public {
        // KRWS 는 owner 가 멀티시그인지 모른다. 사람 지갑 하나를 owner 로 넣고 그 키를 도둑맞으면
        // 감사인이 멈춰도 도둑이 3일 기다렸다가 풀어 버린다.
        address thief = makeAddr("thief");
        KRWS k = new KRWS(thief, auditor);
        vm.prank(auditor);
        k.pause();

        vm.warp(block.timestamp + 3 days);
        vm.prank(thief);
        k.unpause();
        assertFalse(k.paused(), "single key owner unpaused");
    }
}
