// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

/// @title NaiveMultiSig - 6단계에서 처음 만든 멀티시그
/// @notice 처음엔 승인 수만 숫자로 세면 된다고 생각했다.
///         그런데 누가 승인했는지는 안 적어서, 서명자 한 명이 approve 를 두 번 부르면 2명이 승인한 걸로 셌다.
///         발행사 키 하나만 훔쳐도 5단계랑 똑같이 혼자 다 할 수 있었다.
contract NaiveMultiSig {
    struct Proposal {
        address target;
        bytes data;
        uint256 approvals;
        bool executed;
    }

    mapping(address => bool) public isSigner;
    uint256 public required;
    Proposal[] public proposals;

    constructor(address[] memory signers_, uint256 required_) {
        for (uint256 i = 0; i < signers_.length; i++) {
            isSigner[signers_[i]] = true;
        }
        required = required_;
    }

    function propose(address target, bytes calldata data) external returns (uint256 id) {
        require(isSigner[msg.sender], "NOT_SIGNER");
        id = proposals.length;
        proposals.push(Proposal({target: target, data: data, approvals: 0, executed: false}));
    }

    // 문제: 서명자인지만 보고 이미 승인했는지는 안 본다
    function approve(uint256 id) external {
        require(isSigner[msg.sender], "NOT_SIGNER");
        proposals[id].approvals++;
    }

    function execute(uint256 id) external {
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        require(p.approvals >= required, "NOT_ENOUGH_APPROVALS");
        p.executed = true;
        (bool ok,) = p.target.call(p.data);
        require(ok, "CALL_FAILED");
    }
}
