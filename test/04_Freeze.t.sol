// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts@5.1.0/access/Ownable.sol";
import {KRWS} from "../src/KRWS.sol";
import {NaiveFreezeKRWS} from "./naive/NaiveFreezeKRWS.sol";

contract FreezeTest is Test {
    KRWS krws;
    NaiveFreezeKRWS naive;

    address issuer = makeAddr("issuer");
    address auditor = makeAddr("auditor");
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    // 보이스피싱 돈을 받은 주소라고 치자
    address mallory = makeAddr("mallory");

    event Frozen(address indexed account);
    event FrozenFundsDestroyed(address indexed account, uint256 amount);

    function setUp() public {
        krws = new KRWS(issuer, auditor);
        naive = new NaiveFreezeKRWS(issuer);

        vm.warp(1_763_000_000);
        vm.prank(auditor);
        krws.reportReserve(100_000);

        vm.startPrank(issuer);
        krws.setKyc(alice, true);
        krws.setKyc(bob, true);
        krws.setKyc(mallory, true);
        krws.issue(alice, 10_000);
        krws.issue(mallory, 10_000);
        vm.stopPrank();
    }

    // --- 처음 만든 버전 ---

    function test_Exploit_IssuerDestroysUnfrozenBalance() public {
        vm.prank(issuer);
        naive.issue(alice, 10_000);

        // alice 는 동결된 적도 없는데 발행사가 바로 잔고를 지운다. 1단계 burn(from) 문제가 돌아왔다.
        vm.prank(issuer);
        naive.destroyFunds(alice);

        assertEq(naive.balanceOf(alice), 0, "alice erased without freeze");
    }

    // --- 고친 버전 ---

    function test_Fix_CannotDestroyUnfrozen() public {
        vm.prank(issuer);
        vm.expectRevert(bytes("NOT_FROZEN"));
        krws.destroyFrozenFunds(alice);

        assertEq(krws.balanceOf(alice), 10_000, "alice kept");
    }

    function test_Fix_MustWaitBeforeDestroy() public {
        vm.prank(issuer);
        krws.freeze(mallory);

        // 동결한 바로 다음엔 못 태운다
        vm.prank(issuer);
        vm.expectRevert(bytes("WAIT_NOT_OVER"));
        krws.destroyFrozenFunds(mallory);

        // 7일에서 1초 모자라도 못 태운다
        vm.warp(block.timestamp + 7 days - 1);
        vm.prank(issuer);
        vm.expectRevert(bytes("WAIT_NOT_OVER"));
        krws.destroyFrozenFunds(mallory);
    }

    function test_Fix_FrozenCannotSendReceiveRedeem() public {
        vm.prank(issuer);
        krws.freeze(mallory);

        // 보내기
        vm.prank(mallory);
        vm.expectRevert(bytes("FROZEN"));
        krws.transfer(bob, 1_000);

        // 받기
        vm.prank(alice);
        vm.expectRevert(bytes("FROZEN"));
        krws.transfer(mallory, 1_000);

        // 상환 (원화로 바꿔서 빼 가기)
        vm.prank(mallory);
        vm.expectRevert(bytes("FROZEN"));
        krws.redeem(1_000);
    }

    function test_Fix_FrozenCannotMoveByApprove() public {
        // 동결 전에 공범 bob 한테 approve 해 둔다
        vm.prank(mallory);
        krws.approve(bob, 10_000);

        vm.prank(issuer);
        krws.freeze(mallory);

        // bob 이 대신 옮기려고 해도 보내는 쪽(mallory)이 동결이라 막힌다
        vm.prank(bob);
        vm.expectRevert(bytes("FROZEN"));
        krws.transferFrom(mallory, bob, 10_000);
    }

    function test_Fix_OnlyIssuerCanFreeze() public {
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, auditor));
        krws.freeze(mallory);

        vm.prank(issuer);
        krws.freeze(mallory);

        // 동결된 본인이 풀 수도 없다
        vm.prank(mallory);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, mallory));
        krws.unfreeze(mallory);

        // 7일이 지나도 태우는 건 발행사만 된다
        vm.warp(block.timestamp + 7 days);
        vm.prank(auditor);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, auditor));
        krws.destroyFrozenFunds(mallory);
    }

    function test_Destroy_AfterWait() public {
        vm.expectEmit(true, false, false, false);
        emit Frozen(mallory);
        vm.prank(issuer);
        krws.freeze(mallory);

        // 정확히 7일이 되면 태울 수 있다
        vm.warp(block.timestamp + 7 days);
        vm.expectEmit(true, false, false, true);
        emit FrozenFundsDestroyed(mallory, 10_000);
        vm.prank(issuer);
        krws.destroyFrozenFunds(mallory);

        assertEq(krws.balanceOf(mallory), 0, "mallory burned");
        assertEq(krws.totalSupply(), 10_000, "only alice left");
    }

    function test_Destroy_RevokedKycFunds() public {
        // 3단계에서 남은 문제: KYC가 취소되면 돈이 지갑에 묶였다
        vm.prank(issuer);
        krws.setKyc(alice, false);

        // 이제는 동결하고 7일 뒤에 태워서 정리할 수 있다
        vm.prank(issuer);
        krws.freeze(alice);
        vm.warp(block.timestamp + 7 days);
        vm.prank(issuer);
        krws.destroyFrozenFunds(alice);

        assertEq(krws.balanceOf(alice), 0, "stuck funds cleared");
    }

    function test_Unfreeze_RestoresUse() public {
        vm.prank(issuer);
        krws.freeze(mallory);

        // 수사 결과 잘못 동결된 걸로 밝혀졌다
        vm.prank(issuer);
        krws.unfreeze(mallory);
        assertEq(krws.frozenAt(mallory), 0, "time cleared");

        vm.prank(mallory);
        krws.transfer(bob, 1_000);
        assertEq(krws.balanceOf(bob), 1_000, "works again");
    }

    function test_Freeze_TwiceReverts() public {
        vm.prank(issuer);
        krws.freeze(mallory);

        // 두 번 동결하면 기다리는 시간이 처음부터 다시 시작돼 버리니까 막는다
        vm.prank(issuer);
        vm.expectRevert(bytes("ALREADY_FROZEN"));
        krws.freeze(mallory);

        vm.prank(issuer);
        vm.expectRevert(bytes("NOT_FROZEN"));
        krws.unfreeze(alice);
    }

    // --- 아직 못 고친 것 ---

    function test_Limit_IssuerCanFreezeAnyone() public {
        // 체인은 법원 명령이 있었는지 모른다. 발행사가 그냥 alice 를 동결하고 7일 기다리면 지울 수 있다.
        vm.prank(issuer);
        krws.freeze(alice);
        vm.warp(block.timestamp + 7 days);
        vm.prank(issuer);
        krws.destroyFrozenFunds(alice);

        assertEq(krws.balanceOf(alice), 0, "alice erased after wait");
    }

    function test_Limit_DestroyedWonCanBeReissued() public {
        vm.prank(issuer);
        krws.freeze(mallory);
        vm.warp(block.timestamp + 7 days);

        // 감사인이 다시 보고한다. 은행 원화 10만 원은 그대로다.
        vm.prank(auditor);
        krws.reportReserve(100_000);

        vm.prank(issuer);
        krws.destroyFrozenFunds(mallory);

        // 태운 만큼 발행량이 줄어서, 은행에 남은 그 원화로 발행사가 새로 찍을 수 있다.
        // 그 원화를 피해자한테 돌려줄지는 체인 밖 절차라 코드에는 없다.
        vm.prank(issuer);
        krws.issue(bob, 90_000);
        assertEq(krws.totalSupply(), 100_000, "reissued destroyed amount");
    }
}
