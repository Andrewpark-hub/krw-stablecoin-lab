// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Test} from "forge-std/Test.sol";
import {KRWS} from "../src/KRWS.sol";
import {NaiveLimitKRWS} from "./naive/NaiveLimitKRWS.sol";

contract LimitPauseTest is Test {
    KRWS krws;
    NaiveLimitKRWS naive;

    address issuer = makeAddr("issuer");
    address auditor = makeAddr("auditor");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    // 발행사 키를 훔친 사람. 체인에서는 issuer 와 똑같이 보인다.
    address thief = makeAddr("thief");

    uint256 constant LIMIT = 100_000_000;

    event Paused(address indexed by);
    event Unpaused(address indexed by);

    function setUp() public {
        krws = new KRWS(issuer, auditor);
        naive = new NaiveLimitKRWS(issuer);

        // 하루가 막 시작된 시각(UTC 0시)으로 맞춘다. 1_763_078_400 / 86400 = 20406 으로 딱 나눠떨어진다.
        vm.warp(1_763_078_400);
        // 한도 테스트는 준비금이 넉넉해야 해서 10억 원으로 보고한다
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);

        vm.startPrank(issuer);
        krws.setKyc(alice, true);
        krws.setKyc(bob, true);
        vm.stopPrank();
    }

    // --- 처음 만든 버전 ---

    function test_Exploit_ThiefRaisesLimit() public {
        // 키를 훔친 사람이 issuer 로 서명한다. 한도부터 올리고 10억 원을 찍는다.
        vm.startPrank(issuer);
        naive.setDailyLimit(type(uint256).max);
        naive.issue(thief, 1_000_000_000);
        vm.stopPrank();

        assertEq(naive.balanceOf(thief), 1_000_000_000, "limit bypassed");
    }

    // --- 고친 버전 ---

    function test_Fix_DailyLimitBlocksOverIssue() public {
        // 준비금은 10억이 있어도 하루엔 1억까지만
        vm.startPrank(issuer);
        krws.issue(alice, 60_000_000);
        krws.issue(alice, 40_000_000);
        vm.expectRevert(bytes("DAILY_LIMIT"));
        krws.issue(alice, 1);
        vm.stopPrank();

        assertEq(krws.issuedToday(), LIMIT, "used up today");
    }

    function test_Fix_LimitResetsNextDay() public {
        vm.prank(issuer);
        krws.issue(alice, LIMIT);

        // 다음 날이 되면 다시 찍을 수 있다 (준비금 보고도 다시 올린다)
        vm.warp(block.timestamp + 1 days);
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);
        vm.prank(issuer);
        krws.issue(alice, LIMIT);

        assertEq(krws.issuedToday(), LIMIT, "new day");
        assertEq(krws.totalSupply(), 2 * LIMIT, "two days total");
    }

    function test_Fix_PauseStopsEverything() public {
        vm.prank(issuer);
        krws.issue(alice, 10_000);

        vm.expectEmit(true, false, false, false);
        emit Paused(auditor);
        vm.prank(auditor);
        krws.pause();

        vm.prank(issuer);
        vm.expectRevert(bytes("PAUSED"));
        krws.issue(alice, 1);

        vm.prank(alice);
        vm.expectRevert(bytes("PAUSED"));
        krws.transfer(bob, 1);

        vm.prank(alice);
        vm.expectRevert(bytes("PAUSED"));
        krws.redeem(1);
    }

    function test_Fix_IssuerCannotUnpause() public {
        // 발행사(또는 키를 훔친 사람)도 멈추는 건 된다
        vm.prank(issuer);
        krws.pause();

        // 그런데 다시 켜는 건 못 한다
        vm.prank(issuer);
        vm.expectRevert(bytes("ONLY_AUDITOR"));
        krws.unpause();

        // 감사인이 확인하고 다시 켠다
        vm.expectEmit(true, false, false, false);
        emit Unpaused(auditor);
        vm.prank(auditor);
        krws.unpause();

        vm.prank(issuer);
        krws.issue(alice, 1);
        assertEq(krws.balanceOf(alice), 1, "works again");
    }

    function test_Fix_OthersCannotPause() public {
        vm.prank(alice);
        vm.expectRevert(bytes("NOT_ALLOWED"));
        krws.pause();
    }

    function test_Pause_TwiceReverts() public {
        vm.prank(auditor);
        vm.expectRevert(bytes("NOT_PAUSED"));
        krws.unpause();

        vm.prank(auditor);
        krws.pause();
        vm.prank(issuer);
        vm.expectRevert(bytes("ALREADY_PAUSED"));
        krws.pause();
    }

    function test_Issue_FailedIssueDoesNotCount() public {
        vm.prank(issuer);
        krws.issue(alice, 90_000_000);

        // 한도를 넘어서 실패한 발행은 오늘 쓴 양에 안 더해진다
        vm.prank(issuer);
        vm.expectRevert(bytes("DAILY_LIMIT"));
        krws.issue(alice, 20_000_000);
        assertEq(krws.issuedToday(), 90_000_000, "not counted");

        // 남은 1천만 원은 그대로 찍을 수 있다
        vm.prank(issuer);
        krws.issue(alice, 10_000_000);
        assertEq(krws.issuedToday(), LIMIT, "rest used");
    }

    // --- 아직 못 고친 것 ---

    function test_Limit_TwiceAroundMidnight() public {
        // 날짜는 UTC 0시에 바뀐다. 23시 59분 59초에 1억, 1초 뒤 0시에 또 1억.
        vm.warp(block.timestamp + 1 days - 1);
        vm.prank(auditor);
        krws.reportReserve(1_000_000_000);
        vm.prank(issuer);
        krws.issue(alice, LIMIT);

        vm.warp(block.timestamp + 1);
        vm.prank(issuer);
        krws.issue(alice, LIMIT);

        // 2초 사이에 2억 원이 나갔다. "24시간에 1억" 이 아니라 "날짜마다 1억" 이라서.
        assertEq(krws.totalSupply(), 2 * LIMIT, "two limits in two seconds");
    }

    function test_Limit_AuditorCanHaltForever() public {
        // 감사인이 멈추고 안 풀면 아무도 못 푼다. 발행사 키를 막으려고 감사인한테 힘을 몰아준 대가다.
        vm.prank(auditor);
        krws.pause();
        vm.warp(block.timestamp + 365 days);

        vm.prank(issuer);
        vm.expectRevert(bytes("ONLY_AUDITOR"));
        krws.unpause();
        assertTrue(krws.paused(), "still paused after a year");
    }
}
