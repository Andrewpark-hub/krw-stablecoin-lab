// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

import {ERC20} from "@openzeppelin/contracts@5.1.0/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts@5.1.0/access/Ownable.sol";

/// @title NaiveLimitKRWS - 5단계에서 처음 만든 버전
/// @notice 처음엔 하루 한도를 나중에 바꿀 수 있게 발행사가 setDailyLimit 으로 정하게 했다.
///         그런데 한도는 발행사 키가 털렸을 때 피해를 줄이려고 만든 건데,
///         키를 훔친 사람도 발행사라서 한도부터 올리고 마음대로 찍을 수 있었다.
contract NaiveLimitKRWS is ERC20, Ownable {
    uint256 public dailyLimit = 100_000_000;
    uint256 public issuedDay;
    uint256 public issuedToday;

    constructor(address issuer) ERC20("Naive Limit KRW Stable", "nlKRWS") Ownable(issuer) {}

    function decimals() public pure override returns (uint8) {
        return 0;
    }

    // 문제: 한도를 지켜야 하는 사람이 한도를 바꾼다
    function setDailyLimit(uint256 newLimit) external onlyOwner {
        dailyLimit = newLimit;
    }

    function issue(address to, uint256 amount) external onlyOwner {
        uint256 today = block.timestamp / 1 days;
        if (today != issuedDay) {
            issuedDay = today;
            issuedToday = 0;
        }
        require(issuedToday + amount <= dailyLimit, "DAILY_LIMIT");
        issuedToday += amount;
        _mint(to, amount);
    }
}
