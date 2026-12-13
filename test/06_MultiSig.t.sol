// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts@5.1.0/access/Ownable.sol";
import {KRWS} from "../src/KRWS.sol";
import {KRWSMultiSig} from "../src/KRWSMultiSig.sol";
import {NaiveMultiSig} from "./naive/NaiveMultiSig.sol";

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

    function _executed(uint256 id) internal view returns (bool done) {
        (,,, done) = ms.proposals(id);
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
        (,, uint256 n,) = ms.proposals(id);
        assertEq(n, 2, "two approvals");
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

    // --- 아직 못 고친 것 ---

    function test_Limit_TwoSignersCanCollude() public {
        // 대표와 준법감시인이 짜면 아무 문제 없는 alice 를 동결하고 7일 뒤 지울 수 있다
        _run(abi.encodeCall(KRWS.freeze, (alice)));
        vm.warp(block.timestamp + 7 days);
        _run(abi.encodeCall(KRWS.destroyFrozenFunds, (alice)));

        assertEq(krws.balanceOf(alice), 0, "two signers erased alice");
    }

    function test_Limit_OldProposalStillExecutes() public {
        // 대표가 올리고 잊어버린 발행 제안
        vm.prank(ceo);
        uint256 id = ms.propose(address(krws), abi.encodeCall(KRWS.issue, (bob, 5_000)));

        // 반년 뒤에 준법감시인이 승인하면 그대로 실행된다. 만료 시간이 없다.
        vm.warp(block.timestamp + 180 days);
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);
        vm.prank(compliance);
        ms.approve(id);
        vm.prank(compliance);
        ms.execute(id);

        assertEq(krws.balanceOf(bob), 5_000, "half-year-old proposal executed");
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
