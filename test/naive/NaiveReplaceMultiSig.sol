// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

/// @title NaiveReplaceMultiSig - 서명자 바꾸기를 처음 넣었을 때 만든 멀티시그
/// @notice 6단계처럼 승인 수를 숫자(approvals)로 저장해 두고, 서명자 바꾸기만 붙였다.
///         그런데 서명자를 바꿔도 그 사람이 전에 남긴 승인은 숫자에 그대로 남아 있었다.
///         나간 사람의 승인 + 남은 한 명의 승인으로 "2명 승인" 이 되어 실행됐다.
contract NaiveReplaceMultiSig {
    struct Proposal {
        address target;
        bytes data;
        uint256 approvals;
        bool executed;
    }

    mapping(address => bool) public isSigner;
    uint256 public immutable required;
    Proposal[] public proposals;
    mapping(uint256 => mapping(address => bool)) public approved;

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
        _approve(id);
    }

    function approve(uint256 id) external {
        require(isSigner[msg.sender], "NOT_SIGNER");
        _approve(id);
    }

    function execute(uint256 id) external {
        require(isSigner[msg.sender], "NOT_SIGNER");
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        // 문제: 저장해 둔 숫자만 본다. 그 숫자 안에 이제 서명자가 아닌 사람 승인이 섞여 있어도 모른다.
        require(p.approvals >= required, "NOT_ENOUGH_APPROVALS");
        p.executed = true;
        (bool ok,) = p.target.call(p.data);
        require(ok, "CALL_FAILED");
    }

    function replaceSigner(address oldSigner, address newSigner) external {
        require(msg.sender == address(this), "ONLY_MULTISIG");
        require(isSigner[oldSigner], "NOT_SIGNER");
        require(newSigner != address(0) && !isSigner[newSigner], "BAD_SIGNER");
        isSigner[oldSigner] = false;
        isSigner[newSigner] = true;
    }

    function _approve(uint256 id) internal {
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        require(!approved[id][msg.sender], "ALREADY_APPROVED");
        approved[id][msg.sender] = true;
        p.approvals++;
    }
}
