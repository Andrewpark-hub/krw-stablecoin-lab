// SPDX-License-Identifier: MIT
pragma solidity 0.8.31;

/// @title KRWSMultiSig - 발행사 키를 여러 명이 나눠 갖는 멀티시그 (6단계)
/// @notice KRWS 의 owner 를 이 컨트랙트로 둔다. 그러면 발행, KYC, 동결, 태우기를
///         서명자 한 명이 아니라 정해진 수(예: 3명 중 2명)가 승인해야 실행할 수 있다.
///         흐름: 한 명이 propose 로 할 일을 올리고(올린 사람은 자동 승인) → 다른 서명자가 approve → 누구든 서명자가 execute.
/// @dev 고친 것: 같은 서명자가 두 번 승인해도 한 번으로만 센다 (test/naive/NaiveMultiSig.sol 반례)
///      고친 것: 올린 지 7일이 지난 제안은 승인도 실행도 안 된다
///      고친 것: 서명자를 바꿀 수 있다. 바꾸는 것도 멀티시그 승인을 거친다.
///               나간 서명자가 남긴 승인은 세지 않는다 (test/naive/NaiveReplaceMultiSig.sol 반례)
///      못 고친 것: 서명자 두 명이 짜면 무엇이든 실행된다. 나머지 한 명을 내보내는 것도 된다.
contract KRWSMultiSig {
    event Proposed(uint256 indexed id, address indexed by, address target, bytes data);
    event Approved(uint256 indexed id, address indexed by);
    event Executed(uint256 indexed id, address indexed by);
    event SignerReplaced(address indexed oldSigner, address indexed newSigner);

    // 제안은 올린 뒤 7일 안에 승인하고 실행해야 한다
    uint256 public constant PROPOSAL_LIFETIME = 7 days;

    struct Proposal {
        address target; // 부를 컨트랙트 (KRWS, 또는 서명자를 바꿀 땐 이 멀티시그 자신)
        bytes data; // 부를 함수와 값 (abi.encodeCall 로 만든 것)
        bool executed;
        uint256 createdAt; // 올린 시각. 만료 확인에 쓴다.
    }

    address[] public signers;
    mapping(address => bool) public isSigner;

    // 실행에 필요한 승인 수. 배포할 때 정하고 못 바꾼다.
    // 서명자는 "바꾸기"만 되고 늘리거나 줄이지는 못해서, 이 값이 서명자 수보다 커지는 일은 없다.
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
        proposals.push(Proposal({target: target, data: data, executed: false, createdAt: block.timestamp}));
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
        require(block.timestamp <= p.createdAt + PROPOSAL_LIFETIME, "EXPIRED");
        require(approvalCount(id) >= required, "NOT_ENOUGH_APPROVALS");
        // 부르기 전에 먼저 실행됨으로 바꿔 둔다. 부르는 도중에 같은 제안을 또 실행하는 걸 막으려고.
        p.executed = true;
        (bool ok,) = p.target.call(p.data);
        // KRWS 쪽에서 막히면(FROZEN, DAILY_LIMIT 등) 여기서 전부 되돌린다. executed 도 다시 false 가 된다.
        require(ok, "CALL_FAILED");
        emit Executed(id, msg.sender);
    }

    // 서명자 한 명을 다른 사람으로 바꾼다. 직접 부를 수 없고 propose 로 올려서 승인을 받아야 한다.
    // (제안의 target 을 이 멀티시그 주소로 두면 execute 할 때 msg.sender 가 이 컨트랙트가 된다)
    function replaceSigner(address oldSigner, address newSigner) external {
        require(msg.sender == address(this), "ONLY_MULTISIG");
        require(isSigner[oldSigner], "NOT_SIGNER");
        require(newSigner != address(0) && !isSigner[newSigner], "BAD_SIGNER");

        for (uint256 i = 0; i < signers.length; i++) {
            if (signers[i] == oldSigner) {
                signers[i] = newSigner;
                break;
            }
        }
        isSigner[oldSigner] = false;
        isSigner[newSigner] = true;
        emit SignerReplaced(oldSigner, newSigner);
    }

    // 지금 서명자 중에서 승인한 사람 수. 승인 수를 숫자로 따로 저장하지 않고 실행할 때마다 센다.
    // 그래야 나간 서명자가 남긴 승인이 빠진다. 서명자가 몇 명뿐이라 반복문 비용은 작다.
    function approvalCount(uint256 id) public view returns (uint256 count) {
        for (uint256 i = 0; i < signers.length; i++) {
            if (approved[id][signers[i]]) count++;
        }
    }

    function proposalCount() external view returns (uint256) {
        return proposals.length;
    }

    function signerCount() external view returns (uint256) {
        return signers.length;
    }

    function _approve(uint256 id) internal {
        Proposal storage p = proposals[id];
        require(!p.executed, "ALREADY_EXECUTED");
        require(block.timestamp <= p.createdAt + PROPOSAL_LIFETIME, "EXPIRED");
        require(!approved[id][msg.sender], "ALREADY_APPROVED");
        approved[id][msg.sender] = true;
        emit Approved(id, msg.sender);
    }
}
