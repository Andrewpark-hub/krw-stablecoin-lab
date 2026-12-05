// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {ERC20} from "@openzeppelin/contracts@5.1.0/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts@5.1.0/access/Ownable.sol";

/// @title NaiveFreezeKRWS - 4단계에서 처음 만든 버전
/// @notice 3단계에서 KYC가 취소된 주소의 돈이 묶이는 문제가 남았다.
///         처음엔 발행사가 묶인 돈을 바로 태울 수 있게 만들면 된다고 생각했다.
///         그런데 이 함수는 동결 여부를 안 봐서, 1단계에서 막았던 "발행사가 아무 지갑이나 지우기"가 다시 됐다.
contract NaiveFreezeKRWS is ERC20, Ownable {
    mapping(address => bool) public isFrozen;

    constructor(address issuer) ERC20("Naive Freeze KRW Stable", "nfKRWS") Ownable(issuer) {}

    function decimals() public pure override returns (uint8) {
        return 0;
    }

    function issue(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    function freeze(address account) external onlyOwner {
        isFrozen[account] = true;
    }

    // 문제: 동결된 주소인지 안 보고, 기다리는 시간도 없이 바로 태운다
    function destroyFunds(address account) external onlyOwner {
        _burn(account, balanceOf(account));
    }

    function _update(address from, address to, uint256 value) internal override {
        require(!isFrozen[from] && !isFrozen[to], "FROZEN");
        super._update(from, to, value);
    }
}
