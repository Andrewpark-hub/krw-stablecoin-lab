// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

/// @title KRWSMultiSig - 발행사 키를 여러 명이 나눠 갖는 멀티시그 (6단계)
/// @notice KRWS 의 owner 를 이 컨트랙트로 둔다. 그러면 발행, KYC, 동결, 태우기를
///         서명자 한 명이 아니라 정해진 수(예: 3명 중 2명)가 승인해야 실행할 수 있다.
///         흐름: 한 명이 propose 로 할 일을 올리고(올린 사람은 자동 승인) → 다른 서명자가 approve → 누구든 서명자가 execute.
/// @dev 고친 것: 같은 서명자가 두 번 승인해도 한 번으로만 센다 (test/naive/NaiveMultiSig.sol 반례)
///      못 고친 것: 서명자 두 명이 짜면 무엇이든 실행된다
///      못 고친 것: 올린 지 오래된 제안도 그대로 실행된다 (만료 시간이 없다)
contract KRWSMultiSig {
    event Proposed(uint256 indexed id, address indexed by, address target, bytes data);
    event Approved(uint256 indexed id, address indexed by);
    event Executed(uint256 indexed id, address indexed by);

    struct Proposal {
        address target; // 부를 컨트랙트 (KRWS)
        bytes data; // 부를 함수와 값 (abi.encodeCall 로 만든 것)
        uint256 approvals; // 지금까지 승인한 서명자 수
        bool executed;
    }

    address[] public signers;
    mapping(address => bool) public isSigner;

    // 실행에 필요한 승인 수. 배포할 때 정하고 못 바꾼다.
    uint256 public immutable required;

    Proposal[] public proposals;

    // 제안 번호 → 서명자 → 승인했는지. 이게 있어야 한 사람이 두 번 승인하는 걸 막는다.
    mapping(uint256 => mapping(address => bool)) public approved;

    modifier onlySigner() {
        require(isSigner[msg.sender], "NOT_SIGNER");
        _;
    }

    constructor(address[] memory signers_, uint256 required_) {
        // 1명이면 멀티시그가 아니고, 서명자 수보다 크면 영원히 실행이 안 된다
        require(required_ >= 2 && required_ <= signers_.length, "BAD_REQUIRED");
        for (uint256 i = 0; i < signers_.length; i++) {
            address s = signers_[i];
            // 같은 주소를 두 번 넣으면 한 사람이 두 표를 갖게 된다
            require(s != address(0) && !isSigner[s], "BAD_SIGNER");
            isSigner[s] = true;
            signers.push(s);
        }
        required = required_;
    }

    // 할 일을 올린다. 올린 사람은 찬성한 걸로 본다.
    function propose(address target, bytes calldata data) external onlySigner returns (uint256 id) {
        id = proposals.length;
        proposals.push(Proposal({target: target, data: data, approvals: 0, executed: false}));
        emit Proposed(id, msg.sender, target, data);
        _approve(id);
    }

    function approve(uint256 id) external onlySigner {
        require(id < proposals.length, "NO_PROPOSAL");
        _approve(id);
    }

    // 승인이 다 모이면 서명자 누구든 실행한다
    function execute(uint256 id) external onlySigner {
        require(id < proposals.length, "NO_PROPOSAL");
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        require(p.approvals >= required, "NOT_ENOUGH_APPROVALS");
        // 부르기 전에 먼저 실행됨으로 바꿔 둔다. 부르는 도중에 같은 제안을 또 실행하는 걸 막으려고.
        p.executed = true;
        (bool ok,) = p.target.call(p.data);
        // KRWS 쪽에서 막히면(FROZEN, DAILY_LIMIT 등) 여기서 전부 되돌린다. executed 도 다시 false 가 된다.
        require(ok, "CALL_FAILED");
        emit Executed(id, msg.sender);
    }

    function proposalCount() external view returns (uint256) {
        return proposals.length;
    }

    function _approve(uint256 id) internal {
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        require(!approved[id][msg.sender], "ALREADY_APPROVED");
        approved[id][msg.sender] = true;
        p.approvals++;
        emit Approved(id, msg.sender);
    }
}
