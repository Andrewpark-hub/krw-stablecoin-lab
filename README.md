# KRW Stablecoin Lab (KRWS)

![Solidity](https://img.shields.io/badge/Solidity-0.8.31-363636?logo=solidity)
![Foundry](https://img.shields.io/badge/Foundry-tested-orange)
![OpenZeppelin](https://img.shields.io/badge/OpenZeppelin-5.1.0-4E5EE4)
![Network](https://img.shields.io/badge/Network-Sepolia-lightgrey)

원화 스테이블코인을 발행사 입장에서 처음부터 만들어 보는 실습 레포입니다. **1 KRWS = 1원**으로 정하고, 발행과 상환부터 시작해서 준비금 확인, KYC, 동결, 발행 한도, 멀티시그처럼 실제 발행사가 갖춰야 할 기능을 한 단계씩 붙여 나갈 계획입니다. 나중에는 직접 만들고 있는 체인 [KRES](https://github.com/Andrewpark-hub/kres) 위로 옮기는 것까지 해 볼 생각입니다.

> ⚠️ 테스트넷 학습용입니다. 실제 원화와 교환되지 않고, 메인넷에 배포하지 않습니다. 이미 있는 다른 원화 토큰(KRWT 등)과는 관련이 없습니다.

## 왜 만드나

국내에서는 원화 스테이블코인을 허용하는 디지털자산기본법이 논의되고 있다. 지금까지 나온 안들은 금융위원회 인가, 준비자산 100% 보유, 최소 자기자본을 공통으로 담고 있고, 자기자본 기준은 안마다 5억, 10억, 50억 원으로 다르다. 2026년 1월 보도로는 처음엔 은행 중심 컨소시엄부터 발행을 허용하는 방향이다. 2026년 10월 기준으로도 법은 아직 만들어지지 않았다.

법이 정해지면 발행사는 이 조건들을 코드로 지켜야 한다. 그래서 단계마다 "이 조건을 컨트랙트로 어떻게 지키나, 어디까지는 코드로 못 지키나"를 직접 확인해 보려고 한다.

- 민병덕 의원 디지털자산기본법 발의 (자본금 5억 원): [파이낸셜뉴스 2025-06-16](https://www.fnnews.com/news/202506161308049313)
- 자기자본 10억 원 안: [딜사이트](https://dealsite.co.kr/articles/143153)
- 은행 중심 단계적 허용, 자기자본 50억 원 전망: [파이낸셜뉴스 2026-01-07](https://www.fnnews.com/news/202601071047230515)
- 발행 자격이 아직 쟁점: [CEO스코어데일리 2026-10-21](https://ceoscoredaily.com/page/view/2026102116085383431)

## 프로젝트 핵심 요소 (1단계)

1. **발행은 발행사만**
   - 고객이 은행에 원화를 넣으면 발행사가 `issue(to, amount)` 로 같은 금액을 찍어 준다.
   - 발행사 말고 다른 주소가 부르면 `OwnableUnauthorizedAccount` 로 막힌다 (`test_Fix_OnlyIssuerCanIssue`).
   - 0원 발행은 `ZERO_AMOUNT` 로 막는다 (`test_Issue_ZeroAmountReverts`).

2. **상환은 보유자가 직접 태워서 신청**
   - 처음엔 발행사가 `burn(from, amount)` 로 태워 주면 된다고 생각했다 (`test/naive/NaiveKRWS.sol`). 그런데 이러면 발행사가 고객 동의 없이 아무 지갑의 잔고나 지울 수 있었다 (`test_Exploit_IssuerErasesBalance`).
   - 고친 버전은 `redeem(amount)` 하나만 두고, 부른 사람 자기 잔고만 태운다. 발행사가 불러도 발행사 잔고에서 빠지려다 실패한다 (`test_Fix_IssuerCannotBurnOthers`).
   - 태울 때 상환 번호(`redeemCount`)를 붙여 `RedeemRequested` 이벤트를 남긴다. 발행사는 이 번호로 은행 송금 내역과 맞춰 본다 (`test_Redeem_BurnsOwnTokens`).

3. **소수점 없음**
   - 원화는 1원 밑으로 안 쪼개서 `decimals()` 를 0으로 뒀다. USDC는 6이다.
   - 1 KRWS를 보내면 1원이 그대로 간다 (`test_Transfer_WholeWonOnly`).

## 프로젝트 핵심 요소 (2단계)

1단계에서는 은행에 원화가 한 푼도 없어도 발행사가 1조 원어치를 찍을 수 있었다. 법안들이 공통으로 요구하는 "준비자산 100% 보유"를 코드로 지키는 단계다.

1. **준비금보다 많이 못 찍음**
   - `issue` 할 때 `totalSupply() + amount <= reserve` 를 확인한다. 이번에 찍는 양만 보지 않고 이미 나간 양까지 더한다 (`test_Issue_CountsAlreadyIssued`).
   - 딱 준비금만큼은 되고 1원만 넘어도 `NOT_ENOUGH_RESERVE` 로 막힌다 (`test_Issue_UpToReserve`).
   - 은행 잔고가 줄었다고 보고가 올라오면 새 발행만 막히고, 이미 가진 토큰은 그대로 주고받을 수 있다 (`test_Reserve_DropBelowSupply`).

2. **준비금은 발행사가 아니라 감사인이 올림**
   - 처음엔 발행사가 은행 잔고를 직접 올리게 만들었다 (`test/naive/NaiveReserveKRWS.sol`). 그런데 발행사가 "1조 원 있음" 이라고 올리고 바로 1조 원을 찍으면 검사가 아무 의미가 없었다 (`test_Exploit_IssuerReportsFakeReserve`).
   - 고친 버전은 생성자에서 감사인 주소(`auditor`)를 따로 받고, `reportReserve` 는 감사인만 부를 수 있다 (`test_Fix_OnlyAuditorCanReport`).
   - 감사인과 발행사를 같은 주소로 만들면 생성자에서 `AUDITOR_IS_ISSUER` 로 막는다 (`test_Fix_AuditorCannotBeIssuer`).

3. **보고는 하루만 유효**
   - 감사인이 한 달 전에 올린 숫자를 믿고 계속 찍으면 안 된다. 보고하고 하루(`REPORT_VALID_FOR = 1 days`)가 지나면 `RESERVE_REPORT_OLD` 로 발행이 멈춘다 (`test_Fix_OldReportBlocksIssue`).
   - 정확히 하루가 된 시점까지는 된다 (`test_Issue_ReportValidForExactlyOneDay`).
   - 보고가 한 번도 없으면 올린 시각이 0이라 이 검사에서 먼저 막힌다 (`test_Fix_IssueWithoutReserveReverts`).

### 그리고 아직 못 고친 것

- 감사인이 은행 잔고를 거짓으로 올리면 코드로는 알 수 없다 (`test_Limit_AuditorCanLie`). 발행사 혼자 거짓말하던 걸 두 곳이 짜야 가능하게 바꾼 것까지다. 5단계부터는 하루 한도 때문에 그렇게 찍어도 하루 1억 원까지다.
- 상환하면 은행에서 원화가 빠져나가는데, 감사인이 새로 올리기 전까지 `reserve` 는 예전 숫자 그대로다. 그 사이 발행사가 빠진 만큼 다시 찍을 수 있다 (`test_Limit_ReserveNotUpdatedAfterRedeem`). 보고를 하루만 믿게 해서 그 기간을 하루로 줄인 정도다.
- `RedeemRequested` 는 신청 기록일 뿐이다. 발행사가 실제로 원화를 보냈는지는 체인에서 알 수 없다.
- 발행사 키 하나가 털리면 준비금 안에서는 마음대로 찍을 수 있다. → 6단계에서 발행사를 3명 중 2명 멀티시그로 바꿔서 키 하나로는 못 찍는다 (`test_Fix_StolenKeyCannotCallDirectly`).

## 프로젝트 핵심 요소 (3단계)

2단계까지는 지갑 주소만 있으면 누구나 KRWS를 받고 보낼 수 있었다. 은행 돈이랑 바꿀 수 있는 토큰이라 은행 계좌처럼 신분 확인(KYC)을 거친 사람만 쓰게 하는 단계다.

1. **발행사가 KYC 결과를 올림**
   - 신분증 확인은 체인 밖에서 하고, 발행사가 `setKyc(주소, true)` 로 결과만 올린다. 취소할 땐 `false` 를 올린다 (`test_Kyc_SetAndRevoke`).
   - 발행사 말고는 못 바꾼다. 본인이 자기 주소를 확인된 걸로 바꾸는 것도, 감사인이 바꾸는 것도 막힌다 (`test_Fix_OnlyIssuerCanSetKyc`).

2. **발행할 때만이 아니라 모든 이동에서 확인**
   - 처음엔 `issue` 에서만 받는 사람 KYC를 봤다 (`test/naive/NaiveKycKRWS.sol`). 그런데 확인된 alice 한테 찍고 alice 가 확인 안 된 mallory 한테 보내면 그냥 갔다 (`test_Exploit_UnverifiedGetsTokensByTransfer`).
   - 고친 버전은 OpenZeppelin ERC20 의 `_update` 를 덮어썼다. 발행, 전송, `transferFrom`, 상환이 전부 이 함수를 지나서 한 군데만 고치면 된다.
   - 보내는 쪽과 받는 쪽을 둘 다 본다. 발행이면 보내는 쪽이 0 주소, 상환이면 받는 쪽이 0 주소라 그쪽은 건너뛴다.
   - 확인 안 된 주소로는 발행도 전송도 `NOT_VERIFIED` 로 막힌다 (`test_Fix_IssueToUnverifiedReverts`, `test_Fix_TransferToUnverifiedReverts`). 확인이 취소된 주소는 보내는 것도 막힌다 (`test_Fix_RevokedCannotSend`).

### 그리고 아직 못 고친 것 (3단계)

- 확인이 취소된 주소의 토큰은 보낼 수도 상환할 수도 없이 그 지갑에 묶인다. 발행량에도 계속 잡힌다 (`test_Limit_RevokedTokensStuck`). 묶인 돈을 어떻게 처리할지는 4단계 동결에서 같이 정한다. → 4단계에서 동결하고 7일 뒤에 태우는 걸로 정리했다 (`test_Destroy_RevokedKycFunds`).
- 발행사가 신분 확인 없이 아무 주소나 `true` 로 올려도 체인은 모른다 (`test_Limit_IssuerCanVerifyAnyone`). 2단계 감사인처럼 KYC도 다른 곳이 확인하게 할지는 아직 안 정했다.
- `transferFrom` 은 보내는 쪽과 받는 쪽만 보고 버튼을 누른 사람(spender)은 안 본다. alice 가 approve 해 주면 KYC 없는 mallory 도 alice 돈을 bob 한테 옮길 수 있다 (`test_Limit_UnverifiedSpenderCanMove`). 9단계에서 Uniswap 라우터가 이 자리에 들어가니까 그때 다시 본다.

## 프로젝트 핵심 요소 (4단계)

USDT, USDC 같은 실제 스테이블코인에는 범죄 자금을 받은 주소를 막는 동결 기능이 있다. 3단계에서 KYC가 취소된 주소의 돈이 묶이는 문제도 남아 있어서, 동결과 묶인 돈 정리를 같이 넣는 단계다.

1. **동결된 주소는 보내기, 받기, 상환이 다 막힘**
   - 발행사가 `freeze(주소)` 를 부르면 `isFrozen` 이 켜지고 그 시각을 `frozenAt` 에 남긴다.
   - 3단계 KYC 검사와 같은 `_update` 맨 앞에서 보내는 쪽과 받는 쪽을 둘 다 본다. 그래서 `transfer`, 원화로 바꿔 빼 가는 `redeem` 이 전부 `FROZEN` 으로 막힌다 (`test_Fix_FrozenCannotSendReceiveRedeem`).
   - 동결 전에 공범한테 approve 해 둬도 `transferFrom` 에서 보내는 쪽이 동결이라 못 빼 간다 (`test_Fix_FrozenCannotMoveByApprove`).
   - 동결, 해제, 태우기는 발행사만 할 수 있다. 감사인도, 동결된 본인도 못 푼다 (`test_Fix_OnlyIssuerCanFreeze`).
   - 잘못 동결했으면 `unfreeze` 로 풀고 다시 쓸 수 있다 (`test_Unfreeze_RestoresUse`). 이미 동결된 주소를 또 동결하면 기다리는 시간이 처음부터 다시 시작돼 버리니까 `ALREADY_FROZEN` 으로 막는다 (`test_Freeze_TwiceReverts`).

2. **묶인 돈은 동결한 주소만, 7일 뒤에만 태움**
   - 처음엔 발행사가 묶인 돈을 바로 태울 수 있게 `destroyFunds(주소)` 를 만들었다 (`test/naive/NaiveFreezeKRWS.sol`). 그런데 이 함수는 동결 여부를 안 봐서, 동결된 적 없는 alice 잔고도 바로 지워졌다. 1단계에서 막은 `burn(from)` 문제가 다시 생긴 것이다 (`test_Exploit_IssuerDestroysUnfrozenBalance`).
   - 고친 버전 `destroyFrozenFunds` 는 동결 안 된 주소면 `NOT_FROZEN` 으로 막는다 (`test_Fix_CannotDestroyUnfrozen`).
   - 동결하고 `DESTROY_WAIT = 7 days` 가 지나야 태울 수 있다. 1초라도 모자라면 `WAIT_NOT_OVER` 다 (`test_Fix_MustWaitBeforeDestroy`, `test_Destroy_AfterWait`). 그 사이에 주인이 체인 밖에서 이의를 낼 시간을 준다.
   - 3단계에서 묶였던 KYC 취소 주소의 돈도 이제 동결하고 7일 뒤에 정리할 수 있다 (`test_Destroy_RevokedKycFunds`).

### 그리고 아직 못 고친 것 (4단계)

- 체인은 법원 명령이나 수사기관 요청이 있었는지 모른다. 발행사가 그냥 alice 를 동결하고 7일 기다리면 지울 수 있다 (`test_Limit_IssuerCanFreezeAnyone`). 바로 지우던 걸 "동결 기록을 남기고 7일 기다려야" 지울 수 있게 늦춘 것까지다. 동결 사유를 공개하지 않고 증명하는 방법과 동결 제안이 미리 새는 문제는 [stablecoin-freeze-zk-lab](https://github.com/Andrewpark-hub/stablecoin-freeze-zk-lab) 에서 따로 다뤘다. → 6단계부터는 발행사 안에서도 두 명이 승인해야 동결된다 (`test_Fix_FreezeNeedsTwoSigners`).
- 태우면 발행량은 줄지만 은행 원화는 그대로라, 발행사가 그만큼 새로 찍을 수 있다 (`test_Limit_DestroyedWonCanBeReissued`). 그 원화를 피해자한테 돌려줄지는 체인 밖 절차라 코드에는 없다.

## 프로젝트 핵심 요소 (5단계)

4단계까지는 발행사 키 하나만 털리면 준비금 안에서 한 번에 다 찍을 수 있었고, 사고가 나도 전체를 멈출 방법이 없었다. K-Gold 레포([kgold-reserve-breaker-lab](https://github.com/Andrewpark-hub/kgold-reserve-breaker-lab))의 서킷브레이커를 가져와서 피해 크기를 묶는 단계다.

1. **하루 발행 한도 1억 원**
   - `issue` 할 때 그날 찍은 양(`issuedToday`)에 이번 양을 더해서 `DAILY_ISSUE_LIMIT = 100_000_000` 을 넘으면 `DAILY_LIMIT` 로 막는다. 준비금이 10억 원 있어도 하루엔 1억 원까지다 (`test_Fix_DailyLimitBlocksOverIssue`).
   - 날짜는 `block.timestamp / 1 days` 로 센다. 날이 바뀌면 0부터 다시 센다 (`test_Fix_LimitResetsNextDay`).
   - 실패한 발행은 오늘 쓴 양에 안 더해진다 (`test_Issue_FailedIssueDoesNotCount`).

2. **한도는 함수가 아니라 상수**
   - 처음엔 나중에 바꿀 수 있게 발행사가 `setDailyLimit` 으로 정하게 했다 (`test/naive/NaiveLimitKRWS.sol`). 그런데 한도는 발행사 키가 털렸을 때를 대비한 건데, 키를 훔친 사람도 체인에서는 발행사라서 한도부터 올리고 10억 원을 찍었다 (`test_Exploit_ThiefRaisesLimit`).
   - 고친 버전은 `constant` 로 박아 뒀다. 바꾸려면 새로 배포해야 한다. 6단계에서 다시 봤는데 그대로 상수로 뒀다. 멀티시그로 바꾸게 해도 서명자 두 명이 짜면 올릴 수 있어서, 법이 바뀔 때 새로 배포하는 쪽이 낫다고 봤다.

3. **긴급 정지는 둘 다, 다시 켜기는 감사인만**
   - `pause()` 는 발행사나 감사인 누구든 부를 수 있고, 켜지면 `_update` 맨 앞에서 발행, 전송, 상환이 전부 `PAUSED` 로 멈춘다 (`test_Fix_PauseStopsEverything`). 둘 말고 다른 주소는 `NOT_ALLOWED` 다 (`test_Fix_OthersCannotPause`).
   - `unpause()` 는 감사인만 된다. 발행사 키를 훔친 사람이 정지를 바로 풀지 못하게 하려는 것이다 (`test_Fix_IssuerCannotUnpause`).
   - 이미 멈췄는데 또 멈추거나, 안 멈췄는데 풀면 `ALREADY_PAUSED`, `NOT_PAUSED` 로 막는다 (`test_Pause_TwiceReverts`).

### 그리고 아직 못 고친 것 (5단계)

- "24시간에 1억" 이 아니라 "날짜마다 1억" 이라서, UTC 23시 59분 59초에 1억, 1초 뒤 0시에 또 1억을 찍을 수 있다. 2초 사이에 2억 원이 나간다 (`test_Limit_TwiceAroundMidnight`). 지난 24시간을 계속 세려면 발행 기록을 쌓아 둬야 해서 이번엔 단순한 쪽을 골랐다.
- 감사인이 멈추고 안 풀면 아무도 못 푼다 (`test_Limit_AuditorCanHaltForever`). 발행사를 막으려고 감사인한테 힘을 몰아준 대가다. → 6단계에서 정지가 3일 넘으면 발행사(멀티시그)도 풀 수 있게 고쳤다 (`test_Fix_MultisigUnpausesAfterAuditorStuck`).
- 4단계 `destroyFrozenFunds` 는 `super._update` 로 검사를 건너뛰어서 정지 중에도 태울 수 있다. 돈이 새로 나가는 건 아니라 그대로 뒀다. → 6단계에서 정지 중엔 태우기도 `PAUSED` 로 막았다 (`test_Fix_DestroyBlockedWhilePaused`). 사고 조사 중에 기록을 지우는 일은 없어야 해서다.

## 프로젝트 핵심 요소 (6단계)

5단계까지 발행사는 지갑 하나(키 하나)였다. 한도와 정지로 피해 크기는 줄였지만, 그 키 하나만 있으면 발행, KYC, 동결, 태우기를 혼자 다 할 수 있었다. 은행에서 큰 거래를 담당자 한 명이 아니라 결재 두 단계로 처리하는 것처럼, 발행사 키를 세 사람이 나눠 갖는 단계다.

1. **발행사를 3명 중 2명 멀티시그로**
   - `src/KRWSMultiSig.sol` 을 따로 만들고, KRWS 를 배포할 때 owner 자리에 사람 지갑 대신 이 컨트랙트 주소를 넣는다. 서명자는 대표, 준법감시인, 리스크 담당 셋이고 2명이 승인해야 한다.
   - 한 명이 `propose(대상, 부를 함수)` 로 할 일을 올리면 올린 사람은 찬성으로 친다. 다른 서명자가 `approve` 하면 `execute` 로 실행된다 (`test_Fix_TwoSignersCanIssue`).
   - 서명자 지갑으로 KRWS 를 바로 부르면 owner 가 아니라서 막힌다. 대표 키를 훔쳐도 혼자서는 아무것도 못 찍는다 (`test_Fix_StolenKeyCannotCallDirectly`).
   - 4단계에서 발행사 혼자 정하던 동결도 이제 두 명이 필요하다 (`test_Fix_FreezeNeedsTwoSigners`). 서명자가 아닌 주소는 올리기, 승인, 실행 다 `NOT_SIGNER` 다 (`test_Fix_OutsiderCannotUse`).

2. **누가 승인했는지 적어 둠**
   - 처음엔 승인 수만 숫자로 셌다 (`test/naive/NaiveMultiSig.sol`). 그런데 누가 승인했는지는 안 적어서, 대표 키 하나로 `approve` 를 두 번 부르니 "2명 승인" 이 되어 하루 한도 1억 원을 혼자 다 찍었다 (`test_Exploit_OneKeyApprovesTwice`).
   - 고친 버전은 `approved[제안 번호][서명자]` 를 남기고, 이미 승인한 사람이 또 하면 `ALREADY_APPROVED` 로 막는다 (`test_Fix_SameSignerCannotApproveTwice`).
   - 같은 제안을 두 번 실행해서 두 번 찍는 것도 `ALREADY_EXECUTED` 로 막는다 (`test_Fix_CannotExecuteTwice`).
   - KRWS 쪽에서 막히면(한도 초과, 동결 등) 실행 전체가 `CALL_FAILED` 로 되돌아가고, 실행됨 표시도 같이 되돌아간다 (`test_Fix_FailedCallRollsBack`).
   - 배포할 때 필요 승인 수가 1이거나 서명자 수보다 크면 `BAD_REQUIRED`, 같은 주소를 두 번 넣거나 0 주소를 넣으면 `BAD_SIGNER` 다 (`test_Constructor_*` 4개).

3. **5단계에서 남긴 정지 문제 두 개**
   - 감사인이 멈추고 안 풀어도 3일(`AUDITOR_PAUSE_MAX`)이 지나면 발행사가 풀 수 있다. 발행사가 멀티시그라서 키 하나 훔친 사람은 3일을 기다려도 못 푼다. 다른 주소는 여전히 `ONLY_AUDITOR` 다 (`test_Fix_MultisigUnpausesAfterAuditorStuck`).
   - 정지 중에는 동결 잔고 태우기도 막았다 (`test_Fix_DestroyBlockedWhilePaused`).

4. **제안 만료와 서명자 바꾸기 (12-19 추가)**
   - 6단계 처음엔 올린 지 반년 된 제안도 그대로 실행됐다. 이제 제안은 올린 뒤 7일(`PROPOSAL_LIFETIME`) 안에 승인하고 실행해야 한다. 7일째 되는 순간까지는 되고, 1초라도 지나면 승인과 실행 둘 다 `EXPIRED` 다 (`test_Fix_ProposalExpiresAfterSevenDays`, `test_Fix_OldProposalCannotRun`). 정말 필요한 일이면 새로 올려서 다시 승인받는다.
   - 담당자가 바뀌거나 키를 잃어버렸을 때 `replaceSigner(나가는 사람, 들어오는 사람)` 로 바꾼다. 서명자가 직접 부르면 `ONLY_MULTISIG` 로 막히고, 다른 일처럼 propose 로 올려서 두 명 승인을 받아야 한다. 제안의 대상을 KRWS 가 아니라 멀티시그 자신으로 두면 된다 (`test_Fix_ReplaceSignerOnlyThroughMultisig`, `test_Fix_ReplaceSignerWithTwoApprovals`).
   - 서명자는 바꾸기만 되고 늘리거나 줄이지는 못한다. 그래서 "3명 중 2명" 이 배포 뒤에도 그대로 유지된다. 서명자가 아닌 사람을 바꾸려 하거나 0 주소, 이미 서명자인 사람을 넣으면 실행이 실패한다 (`test_Fix_ReplaceSignerBadInput`).
   - 처음엔 6단계처럼 승인 수를 숫자로 저장해 두고 바꾸기만 붙였다 (`test/naive/NaiveReplaceMultiSig.sol`). 그랬더니 퇴사하는 리스크 담당이 올려 둔 1억 발행 제안이, 그 사람이 나간 뒤에도 승인 1개로 남아 있었다. 대표 혼자 승인했는데 "2명 승인" 이 되어 실행됐다 (`test_Exploit_RemovedSignerApprovalStillCounts`).
   - 고친 버전은 승인 수를 저장하지 않고, 실행할 때마다 지금 서명자 중 승인한 사람을 센다(`approvalCount`). 나간 사람의 승인은 빠진다 (`test_Fix_RemovedSignerApprovalDoesNotCount`). 서명자가 세 명뿐이라 매번 세도 가스가 크게 들지 않는다.

### 그리고 아직 못 고친 것 (6단계)

- 서명자 두 명이 짜면 무엇이든 된다. 대표와 준법감시인이 아무 문제 없는 alice 를 동결하고 7일 뒤 지울 수 있다 (`test_Limit_TwoSignersCanCollude`). 한 명이 하던 걸 두 명이 짜야 하게 바꾼 것까지다.
- ~~제안에 만료 시간이 없다.~~ → 12-19 에 7일 만료를 넣었다 (`test_Fix_OldProposalCannotRun`).
- KRWS 는 owner 가 멀티시그인지 모른다. 사람 지갑 하나를 owner 로 넣으면 그 키를 훔친 사람이 감사인 정지를 3일 뒤에 풀어 버린다 (`test_Limit_SingleKeyOwnerUnpauses`). 배포하는 사람이 멀티시그를 넣어야 한다.
- 긴급 정지도 발행사 쪽은 두 명이 있어야 걸 수 있어서 5단계보다 느려졌다. 급할 땐 감사인 혼자 거는 걸로 버틴다.
- ~~서명자를 바꾸는 기능이 없다.~~ → 12-19 에 멀티시그 승인으로 바꾸게 했다. 다만 세 명 중 두 명이 키를 한꺼번에 잃어버리면 승인할 사람이 없어서 여전히 바꿀 수 없다.
- 서명자 바꾸기도 두 명이면 된다. 대표와 준법감시인이 짜면 반대하는 리스크 담당을 자기 사람으로 바꿀 수 있다 (`test_Limit_TwoSignersCanKickOutThird`). 위의 "두 명이 짜면 무엇이든 된다" 와 같은 문제다.

## 프로젝트 핵심 요소 (7단계)

지금까지는 테스트 코드로만 확인했다. 은행이나 감독기관 사람이 보는 건 코드가 아니라 화면이라서, 체인에 있는 숫자를 그대로 읽어서 보여 주는 화면을 만들었다. 내 컴퓨터(anvil)에서 먼저 돌려 보고 Sepolia 테스트넷에 올렸다.

**Sepolia 배포 (2026-12-19, Sourcify `exact_match`)**

| 컨트랙트 | 주소 |
| --- | --- |
| KRWS | [`0x60bc1B98474137d71CBadF5B93F47b56e223Ca3b`](https://sepolia.etherscan.io/address/0x60bc1B98474137d71CBadF5B93F47b56e223Ca3b) |
| KRWSMultiSig | [`0xb9D58aCAf850D955AE48dAF77A3a3E14C814008C`](https://sepolia.etherscan.io/address/0xb9D58aCAf850D955AE48dAF77A3a3E14C814008C) |

서명자는 3명 중 2명이다. 대표와 준법감시인은 배포용 테스트 지갑, 리스크 담당은 내 MetaMask, 감사인도 테스트 지갑이다. 감사인 보고 5억 원, 리스크 담당 지갑에 1천만 원 발행까지 해 두었고, 리스크 담당이 화면에서 직접 승인해 볼 500만 원 발행 제안(#2)을 남겨 두었다. 이 제안은 7일 뒤 만료되고, 준비금 보고는 24시간마다 감사인이 다시 올려야 발행이 된다.

1. **지급준비 검증 화면**
   - 감사인이 보고한 은행 잔고와 총 발행량을 나란히 보여 주고 담보율을 계산한다.
   - "준비금 ≥ 총 발행량", "보고가 24시간 안", "긴급 정지 아님" 세 가지를 체크 표시로 보여 준다. 셋 다 맞아야 발행이 된다. 계산 순서는 `KRWS.issue()` 의 검사 순서를 그대로 따라 했다.
   - 지금 더 찍을 수 있는 양은 준비금 여유와 오늘 남은 하루 한도 중 작은 쪽이다.
   - 감사인 계정으로 접속하면 여기서 보고를 올린다.
2. **멀티시그 승인 화면**
   - 제안에 담긴 호출 데이터(`data`)를 풀어서 "발행: bob 에게 5,000,000원" 처럼 읽을 수 있게 보여 준다.
   - 서명자마다 승인했는지, 만료까지 얼마나 남았는지, 실행됐는지를 보여 주고 서명자 계정이면 승인과 실행 버튼이 나온다.
   - 발행, KYC, 동결, 동결 풀기, 태우기, 정지 풀기, 서명자 바꾸기를 제안으로 올릴 수 있다.
3. **동결과 정지 화면**: 긴급 정지 상태와 발행사가 언제부터 풀 수 있는지, 보유자별 KYC, 동결, 잔고, 태우기까지 남은 시간.
4. **내 지갑 화면**: 잔고, 보내기, 상환 신청. 동결된 주소로 보내면 컨트랙트가 돌려준 이유(`FROZEN`)를 그대로 보여 준다.

화면은 Hallmark 와 Impeccable 두 디자인 검사 도구로 한 번 다듬었다. 배치와 기능은 그대로 두고, 검사가 짚은 것(키보드 포커스 표시가 없음, 어두운 화면에서 버튼 글자 대비, 흰색을 토큰 밖에 직접 씀, 제목 위의 작은 안내 문구, 글자로 넣은 체크 표시)만 고쳤다.

로컬에서는 MetaMask 없이 anvil 테스트 계정(대표, 준법감시인, 리스크 담당, 감사인, alice, bob, mallory)을 골라서 접속한다. anvil 계정은 공개된 테스트 니모닉에서 나오는 거라 로컬에서만 쓴다. 배포 스크립트 `script/DeployLocal.s.sol` 이 컨트랙트 두 개를 올리고, 예시 데이터(준비금 5억, 발행 3건, mallory 동결, 승인 대기 제안 1개)를 넣고, 화면이 읽을 주소를 `frontend/.env.local` 에 적는다.

## 시스템 아키텍처 & 라이프사이클 흐름

```mermaid
sequenceDiagram
    autonumber
    actor A as 고객 (alice)
    participant B as 은행 계좌 (발행사)
    actor I as 발행사 (issuer)
    participant K as KRWS.sol

    Note over A,K: 발행 (test_Redeem_BurnsOwnTokens 앞부분)
    A->>B: 원화 10,000원 입금
    I->>K: issue(alice, 10000)
    K-->>A: 10,000 KRWS

    Note over A,K: 상환 (test_Redeem_BurnsOwnTokens)
    A->>K: redeem(3000)
    K->>K: alice 잔고에서 3,000 태움, redeemCount = 1
    K-->>I: RedeemRequested(1, alice, 3000)
    I->>B: 상환 번호 1번 확인
    B-->>A: 원화 3,000원 송금 (체인 밖)
```

2단계에서 발행 앞에 감사인 보고가 하나 더 붙었다.

```mermaid
sequenceDiagram
    autonumber
    participant B as 은행 계좌 (발행사)
    actor U as 감사인 (auditor)
    actor I as 발행사 (issuer)
    participant K as KRWS.sol

    Note over B,K: 준비금 보고 (test_Issue_UpToReserve)
    U->>B: 잔고 10,000원 확인 (체인 밖)
    U->>K: reportReserve(10000)
    K->>K: reserve = 10000, reserveUpdatedAt = 지금

    Note over B,K: 발행
    I->>K: issue(alice, 10000)
    K->>K: 보고가 하루 안인지, 0 + 10000 <= 10000 인지 확인
    I->>K: issue(alice, 1)
    K-->>I: NOT_ENOUGH_RESERVE
```

3단계에서는 토큰이 움직일 때마다 양쪽 KYC를 본다.

```mermaid
sequenceDiagram
    autonumber
    actor I as 발행사 (issuer)
    actor A as alice (KYC 완료)
    actor M as mallory (KYC 안 함)
    participant K as KRWS.sol

    Note over I,K: KYC 결과 올리기 (test_Kyc_SetAndRevoke)
    I->>K: setKyc(alice, true)

    Note over I,K: 전송 (test_Fix_TransferToUnverifiedReverts)
    I->>K: issue(alice, 10000)
    A->>K: transfer(mallory, 10000)
    K->>K: _update 에서 alice 는 확인됨, mallory 는 아님
    K-->>A: NOT_VERIFIED
```

4단계에서는 동결하고 7일을 기다려야 태울 수 있다.

```mermaid
sequenceDiagram
    autonumber
    actor I as 발행사 (issuer)
    actor M as mallory (범죄 자금 받은 주소)
    actor X as 공범 (approve 받음)
    participant K as KRWS.sol

    Note over I,K: 동결 (test_Fix_FrozenCannotMoveByApprove)
    I->>K: freeze(mallory)
    K->>K: isFrozen = true, frozenAt = 지금
    X->>K: transferFrom(mallory, 공범, 10000)
    K-->>X: FROZEN

    Note over I,K: 태우기 (test_Fix_MustWaitBeforeDestroy, test_Destroy_AfterWait)
    I->>K: destroyFrozenFunds(mallory)
    K-->>I: WAIT_NOT_OVER
    Note over I,K: 7일 뒤
    I->>K: destroyFrozenFunds(mallory)
    K->>K: mallory 잔고 10,000 태움
```

5단계에서는 발행 앞에 하루 한도를, 모든 이동 앞에 정지 스위치를 본다.

```mermaid
sequenceDiagram
    autonumber
    actor T as 키를 훔친 사람 (issuer 키)
    actor U as 감사인 (auditor)
    participant K as KRWS.sol

    Note over T,K: 하루 한도 (test_Fix_DailyLimitBlocksOverIssue)
    T->>K: issue(thief, 100000000)
    K->>K: issuedToday 0 + 1억 <= 1억
    T->>K: issue(thief, 1)
    K-->>T: DAILY_LIMIT

    Note over T,K: 긴급 정지 (test_Fix_IssuerCannotUnpause)
    U->>K: pause()
    T->>K: unpause()
    K-->>T: ONLY_AUDITOR
```

6단계에서는 발행사가 하던 일이 멀티시그를 거친다.

```mermaid
sequenceDiagram
    autonumber
    actor C as 대표 (ceo)
    actor P as 준법감시인 (compliance)
    participant M as KRWSMultiSig.sol
    participant K as KRWS.sol

    Note over C,K: 키 하나로는 안 됨 (test_Fix_SameSignerCannotApproveTwice)
    C->>M: propose(KRWS, freeze(mallory))
    C->>M: approve(0)
    M-->>C: ALREADY_APPROVED

    Note over C,K: 두 명이면 실행 (test_Fix_FreezeNeedsTwoSigners)
    P->>M: approve(0)
    P->>M: execute(0)
    M->>K: freeze(mallory) (owner 가 멀티시그라 통과)
```

## 기술 스택

| 구분 | 사용 기술 |
| --- | --- |
| 언어 | Solidity 0.8.31 (EVM osaka) |
| 라이브러리 | OpenZeppelin Contracts 5.1.0 (ERC20, Ownable). 멀티시그는 라이브러리 없이 직접 작성 |
| 테스트 | Foundry (forge 1.8.1), forge-std 1.17.0 |

## 트러블슈팅 및 환경 최적화

> **문제 상황**
> 검사를 하나씩 지워 보면서 테스트가 잡는지 확인했는데, `redeem` 의 `require(amount > 0, "ZERO_AMOUNT")` 를 지워도 테스트 8개가 전부 통과했다.
>
> **원인 분석**
> `issue` 의 0원 검사 테스트만 만들고 `redeem` 쪽은 안 만들었다. OpenZeppelin `_burn` 은 0을 넣어도 되돌리지 않아서, 검사를 지우면 0원짜리 상환 신청이 그냥 쌓인다.
>
> **해결 방안**
> `test_Redeem_ZeroAmountReverts` 를 추가했다. 지금은 `onlyOwner`, `ZERO_AMOUNT` 두 개, `redeemCount++`, `decimals` 다섯 군데를 각각 지우면 실패하는 테스트가 하나씩 있다.

> **문제 상황 (2단계)**
> 보고가 한 번도 없을 때 발행하면 `RESERVE_REPORT_OLD` 로 막힐 거라고 생각했는데, 테스트에서는 `NOT_ENOUGH_RESERVE` 가 나왔다.
>
> **원인 분석**
> Foundry 테스트는 `block.timestamp` 가 1에서 시작한다. 보고가 없으면 `reserveUpdatedAt` 이 0이라 `1 <= 0 + 1 days` 가 참이 되어 시간 검사를 그냥 통과했다. 실제 체인에서는 지금 시각이 17억 초쯤이라 시간 검사에서 먼저 막힌다. 테스트 환경과 실제 체인에서 다른 에러가 나고 있었다.
>
> **해결 방안**
> `02_Reserve.t.sol` 의 `setUp` 에서 `vm.warp(1_763_000_000)` 으로 2025년 11월쯤 시각으로 옮겼다. 이제 테스트에서도 `RESERVE_REPORT_OLD` 가 나온다. 2단계 검사 여덟 군데(`ONLY_AUDITOR`, `NOT_ENOUGH_RESERVE`, `totalSupply()` 더하기, 시간 검사, `<=` 를 `<` 로, 보고 시각 저장, 준비금 저장, `AUDITOR_IS_ISSUER`)도 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (3단계)**
> `_update` 에 KYC 검사를 넣고 테스트를 돌리니 1, 2단계 테스트 20개 중 11개가 `NOT_VERIFIED` 로 실패했다.
>
> **원인 분석**
> 코드가 틀린 게 아니라 예전 테스트들이 alice, bob 한테 KYC 없이 발행하고 있었다. 이제 그건 막혀야 맞는 동작이다.
>
> **해결 방안**
> `01`, `02` 의 `setUp` 에서 issuer, alice, bob 을 먼저 `setKyc` 해 두니 20개가 다시 통과했다. 3단계 검사 일곱 군데(보내는 쪽 검사, 받는 쪽 검사, 두 군데의 0 주소 건너뛰기, `setKyc` 의 `onlyOwner`, `verified` 값 저장, `KycUpdated` 이벤트)도 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (4단계)**
> `destroyFrozenFunds` 를 처음엔 `_burn(account, amount)` 로 만들었는데, 동결하고 7일이 지나도 태우기 테스트 3개가 `FROZEN` 으로 실패했다.
>
> **원인 분석**
> `_burn` 도 결국 `_update(account, 0, amount)` 를 지난다. 그런데 그 `_update` 맨 앞에 방금 넣은 동결 검사가 있어서, 동결된 주소에서 토큰이 나가는 걸 막고 있었다. 태우려는 주소는 언제나 동결된 주소라 이 함수는 한 번도 성공할 수 없었다.
>
> **해결 방안**
> `destroyFrozenFunds` 안에서만 `super._update(account, address(0), amount)` 로 OpenZeppelin 원래 `_update` 를 바로 불러서 동결, KYC 검사를 건너뛰었다. 덕분에 KYC가 취소된 주소도 같이 태울 수 있다. 4단계 검사 열다섯 군데(보내는 쪽, 받는 쪽 동결 검사, 세 함수의 `onlyOwner`, `ALREADY_FROZEN`, 두 군데 `NOT_FROZEN`, `frozenAt` 저장과 지우기, 동결 풀기, 7일 검사, `>=` 를 `>` 로, 이벤트 두 개)도 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (5단계)**
> 하루 한도를 넣고 돌리니 새로 만든 테스트가 아니라 2단계의 `test_Limit_AuditorCanLie` 가 `DAILY_LIMIT` 로 실패했다.
>
> **원인 분석**
> 이 테스트는 감사인이 1조 원이 있다고 거짓말하면 발행사가 1조 원을 한 번에 찍을 수 있다는 걸 보여 주던 테스트였다. 이제는 하루 1억 원을 넘으니 막히는 게 맞는 동작이다.
>
> **해결 방안**
> 테스트를 지우지 않고 "1조 원은 `DAILY_LIMIT` 로 막히지만 1억 원은 여전히 거짓 준비금으로 찍힌다" 로 고쳤다. 한계가 없어진 게 아니라 크기가 줄어든 거라서 남겨 두는 게 맞다고 봤다. 5단계 검사 열여섯 군데(`PAUSED`, `pause` 권한과 그 안의 발행사, 감사인 각각, `ALREADY_PAUSED`, `NOT_PAUSED`, `ONLY_AUDITOR`, `paused` 켜기와 끄기, 이벤트 두 개, `DAILY_LIMIT`, `<=` 를 `<` 로, 오늘 쓴 양 더하기, 날 바뀌면 0, 날짜 저장)도 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (6단계)**
> 멀티시그를 붙이고 나니 5단계 `test_Limit_AuditorCanHaltForever` 가 실패했다. 그리고 검사를 하나씩 지워 보다가, 생성자의 "필요 승인 수가 서명자 수보다 크면 안 됨" 검사와 `BAD_SIGNER` 검사를 지워도 테스트가 다 통과했다.
>
> **원인 분석**
> 앞의 것은 정지 3일 뒤 발행사도 풀 수 있게 바꿔서 "1년이 지나도 못 푼다" 가 더는 맞지 않게 된 것이다. 뒤의 것은 생성자 테스트 하나에 `new KRWSMultiSig` 네 번을 `vm.expectRevert` 로 이어 붙여 놨는데, 테스트가 쓴 가스가 13,394 밖에 안 됐다. 배포 네 번 치고 너무 적어서, 첫 번째 뒤의 배포는 제대로 확인되지 않고 있었다.
>
> **해결 방안**
> 앞의 테스트는 6단계에서 고친 거라 05 에서 빼고 06 의 `test_Fix_MultisigUnpausesAfterAuditorStuck` 로 옮겼다. 생성자 테스트는 `expectRevert` 하나에 배포 하나씩 4개로 나눴다. 없는 제안 번호(`NO_PROPOSAL`)와 3일 뒤 아무나 풀 수 있는지도 테스트에 넣었다. 그 뒤 6단계 검사 스물세 군데(멀티시그 17, KRWS 6)를 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (6단계 추가, 12-19)**
> 만료와 서명자 바꾸기를 넣고 검사를 하나씩 지워 봤더니, 실행 쪽 만료 검사의 `<=` 를 `<` 로 바꿔도, `SignerReplaced` 이벤트를 지워도 테스트가 다 통과했다. 그래서 "딱 7일째에 실행" 하는 경우를 넣었더니 이번엔 그 테스트가 `CALL_FAILED` 로 실패했다.
>
> **원인 분석**
> 처음 테스트는 7일째에 승인만 해 보고 실행은 7일 1초에만 해 봐서 실행 쪽 경계를 아무도 확인하지 않았다. 이벤트도 확인하는 테스트가 없었다. `CALL_FAILED` 는 멀티시그 문제가 아니었다. 7일이 지나면 2단계 준비금 보고(하루 유효)가 오래돼서 KRWS 의 `issue` 가 `RESERVE_REPORT_OLD` 로 막힌 것이다.
>
> **해결 방안**
> 같은 시각에 제안 두 개를 올리고, 하나는 딱 7일째에 실행되고 다른 하나는 1초 뒤에 `EXPIRED` 로 막히는 걸 한 테스트에서 확인했다. 7일째 실행 전에 감사인 보고를 다시 받게 했다. 서명자 바꾸기 테스트에는 `vm.expectEmit` 을 넣었다. 그 뒤 새로 넣은 검사 열다섯 군데(만료 검사 두 개와 각각의 `<=`, 올린 시각 저장, `ONLY_MULTISIG`, 바꾸기 입력 검사 세 개, 목록 바꾸기, `isSigner` 끄기와 켜기, 이벤트, 승인 세기, 실행 때 승인 수 확인)를 하나씩 지워서 매번 실패하는 테스트가 있는지 확인했다.

> **문제 상황 (7단계)**
> 화면에서 동결된 mallory 로 송금을 눌렀더니 "거래 실패" 만 나오고 왜 막혔는지가 안 나왔다.
>
> **원인 분석**
> 로컬 테스트 계정은 거래를 anvil 에 바로 보낸다. 거래가 블록에 들어간 뒤 되돌아가서(`status: reverted`) 영수증에는 실패했다는 것만 있고 `FROZEN` 같은 이유는 없었다.
>
> **해결 방안**
> 보내기 전에 `simulateContract` 로 한 번 돌려 보게 했다. 막히는 거래는 여기서 이유와 함께 멈추고 체인에는 나가지 않는다. 다시 눌러서 "보내기 막힘: FROZEN" 이 나오는 걸 확인했다.

> **문제 상황 (7단계, Sepolia)**
> 로컬에서 잘 되던 배포 스크립트를 Sepolia 에 돌렸더니 첫 거래(멀티시그 배포)가 실패했다. 가스 여유를 2배로 늘려도 똑같이 실패했다.
>
> **원인 분석**
> 두 번 다 영수증의 `gasUsed` 가 가스 한도와 정확히 같았다(1,389,382 와 2,137,512). 가스가 모자라서 멈춘 것이다. Sepolia 노드에 `eth_estimateGas` 로 직접 물어보니 멀티시그 배포에 약 710만 가스가 든다고 나왔는데, forge(1.8.1) 시뮬레이션은 약 107만으로 잡고 있었다. 실제로 성공한 배포에서도 멀티시그 7,043,194, KRWS 9,247,671 가스를 썼다. 두 값이 왜 이렇게 다른지는 아직 확인하지 못했다.
>
> **해결 방안**
> `--gas-estimate-multiplier 900` 으로 forge 값의 9배를 한도로 잡았다. 거래 하나의 가스 한도(16,777,216)를 넘지 않는 선이다. `--slow` 를 붙여서 하나가 실패하면 뒤의 거래는 안 보내게 했고, 그래서 실패한 두 번은 거래 하나씩만 나갔다. 10개 거래가 모두 성공한 뒤 `cast call` 로 owner, 준비금, 발행량, 제안 승인 수를 다시 읽어 확인했다.

## 실행 가이드 (Quick Start)

사전 조건: [Foundry](https://book.getfoundry.sh/getting-started/installation)

```bash
git clone --recurse-submodules https://github.com/Andrewpark-hub/krw-stablecoin-lab.git
cd krw-stablecoin-lab
forge test -vv
```

화면 (7단계, Node.js 필요). 터미널 두 개를 쓴다.

```bash
anvil
```

```bash
forge script script/DeployLocal.s.sol --rpc-url http://127.0.0.1:8545 --broadcast
cd frontend && npm install && npm run dev
```

브라우저에서 http://localhost:5173 을 열고 오른쪽 위에서 테스트 계정을 고른다. anvil 을 껐다 켜면 배포 스크립트부터 다시 돌린다.

Sepolia 에 올린 컨트랙트로 화면을 보려면 로컬 배포 없이 `cd frontend && npm install && npm run dev` 만 하면 된다(`frontend/.env.local` 이 없으면 Sepolia 로 붙는다). 로컬 배포를 한 번 했다면 `VITE_CHAIN=sepolia npm run dev`. 쓰기는 MetaMask 로 한다.

## 로드맵

| 단계 | 내용 | 상태 |
| --- | --- | --- |
| 1 | 발행사만 발행, 보유자가 직접 상환 | ✅ 2026-11-07 |
| 2 | 준비금 확인: 감사인이 올린 은행 잔고보다 많이 못 찍게 | ✅ 2026-11-14 |
| 3 | KYC: 확인된 주소끼리만 주고받기 | ✅ 2026-11-22 |
| 4 | 동결: 범죄 연루 주소 동결 ([stablecoin-freeze-zk-lab](https://github.com/Andrewpark-hub/stablecoin-freeze-zk-lab) 연결) | ✅ 2026-12-05 |
| 5 | 하루 발행 한도와 긴급 정지 | ✅ 2026-12-05 |
| 6 | 발행 승인을 여러 명 서명으로 (멀티시그) | ✅ 2026-12-13 |
| 7 | 준비금과 발행량을 보여주는 웹 화면 (Sepolia 배포) | ✅ 2026-12-19 |
| 8 | Spring + web3j 백엔드 연결 | |
| 9 | 테스트넷 Uniswap에 KRWS/USDC 풀 만들어 환전 흉내 | |

법안이 바뀌거나 새 기사가 나오면 해당 단계에 반영하고 아래 기록에 남긴다.

## 업데이트 기록

- **2026-12-19** 7단계. `frontend/`(Vite, React, wagmi) 화면 4개(지급준비 검증, 멀티시그 승인, 동결과 정지, 내 지갑), 배포 스크립트 `script/DeployLocal.s.sol`, `script/DeploySepolia.s.sol`. anvil 에서 승인, 실행, 막힌 송금까지 눌러서 확인. Hallmark, Impeccable 검사로 화면 다듬기. Sepolia 배포와 Sourcify 검증.
- **2026-12-19** 6단계 남은 것 두 개. 제안 7일 만료(`PROPOSAL_LIFETIME`), 멀티시그 승인으로 서명자 바꾸기(`replaceSigner`), 승인 수를 저장하지 않고 실행 때 세기(`approvalCount`), 처음 만든 버전 `NaiveReplaceMultiSig.sol`. 6단계 한계 `test_Limit_OldProposalStillExecutes` 는 고쳐서 `test_Fix_OldProposalCannotRun` 으로 바꿈. 06 테스트 18개 → 25개, 전체 테스트 76개.
- **2026-12-13** 6단계. `KRWSMultiSig.sol`(3명 중 2명), KRWS 의 `AUDITOR_PAUSE_MAX`(정지 3일 뒤 발행사도 풀기)와 정지 중 태우기 막기, 처음 만든 버전 `NaiveMultiSig.sol`, 테스트 18개 추가. 5단계 `test_Limit_AuditorCanHaltForever` 는 고쳐서 06 으로 옮김. 전체 테스트 69개.
- **2026-12-05** 5단계. 하루 발행 한도(`DAILY_ISSUE_LIMIT`, 상수)와 `pause`, `unpause`, 처음 만든 버전 `NaiveLimitKRWS.sol`, 테스트 10개 추가. 2단계 `test_Limit_AuditorCanLie` 를 하루 1억 원 기준으로 고침. 전체 테스트 52개.
- **2026-12-05** 4단계. `freeze`, `unfreeze`, `destroyFrozenFunds` 와 `_update` 의 동결 검사, 처음 만든 버전 `NaiveFreezeKRWS.sol`, 테스트 12개 추가. 3단계에서 묶이던 KYC 취소 주소의 돈도 동결 후 정리할 수 있게 됨. 전체 테스트 42개.
- **2026-11-22** 3단계. `setKyc` 와 `_update` 의 KYC 검사, 처음 만든 버전 `NaiveKycKRWS.sol`, 테스트 10개 추가. 1, 2단계 테스트 `setUp` 에 KYC 세 줄 추가. 전체 테스트 30개.
- **2026-11-14** 2단계. 감사인 보고(`reportReserve`)와 발행 조건 두 개, 처음 만든 버전 `NaiveReserveKRWS.sol`, 테스트 12개 추가. 1단계의 `test_Limit_IssueWithoutReserve` 는 고쳐서 `test_Fix_IssueWithoutReserveReverts` 로 옮김. 전체 테스트 20개.
- **2026-11-07** 1단계. `KRWS.sol`, 처음 만든 버전 `NaiveKRWS.sol`, 테스트 9개.

## 파일 구조

```
krw-stablecoin-lab/
├── src/
│   ├── KRWS.sol                 # 원화 스테이블코인 (6단계까지)
│   └── KRWSMultiSig.sol         # 발행사 멀티시그 (3명 중 2명)
├── test/
│   ├── 01_IssueRedeem.t.sol     # 발행, 상환 테스트 8개
│   ├── 02_Reserve.t.sol         # 준비금 테스트 12개
│   ├── 03_Kyc.t.sol             # KYC 테스트 10개
│   ├── 04_Freeze.t.sol          # 동결 테스트 12개
│   ├── 05_LimitPause.t.sol      # 하루 한도, 긴급 정지 테스트 9개
│   ├── 06_MultiSig.t.sol        # 멀티시그 테스트 25개
│   └── naive/
│       ├── NaiveKRWS.sol        # 1단계 처음 만든 버전 (발행사가 남의 잔고를 지움)
│       ├── NaiveReserveKRWS.sol # 2단계 처음 만든 버전 (발행사가 준비금을 직접 올림)
│       ├── NaiveKycKRWS.sol     # 3단계 처음 만든 버전 (발행할 때만 KYC를 봄)
│       ├── NaiveFreezeKRWS.sol  # 4단계 처음 만든 버전 (동결 안 된 지갑도 바로 지움)
│       ├── NaiveLimitKRWS.sol   # 5단계 처음 만든 버전 (발행사가 한도를 바꿈)
│       ├── NaiveMultiSig.sol    # 6단계 처음 만든 버전 (한 명이 두 번 승인)
│       └── NaiveReplaceMultiSig.sol # 6단계 서명자 바꾸기 처음 만든 버전 (나간 사람 승인이 남음)
├── script/
│   ├── DeployLocal.s.sol        # anvil 에 배포하고 예시 데이터 넣기 (7단계)
│   └── DeploySepolia.s.sol      # Sepolia 에 배포 (7단계)
├── frontend/                    # 7단계 화면 (Vite + React + wagmi)
│   └── src/
│       ├── App.jsx              # 계정 연결, 탭, 거래 보내기
│       ├── ReservePanel.jsx     # 지급준비 검증
│       ├── MultisigPanel.jsx    # 멀티시그 제안, 승인, 실행
│       ├── StatusPanel.jsx      # 동결과 정지
│       ├── HolderPanel.jsx      # 내 지갑 (보내기, 상환)
│       ├── Mark.jsx             # 체크, X 아이콘
│       ├── contracts.js         # 화면에서 쓰는 ABI
│       ├── sepolia.json         # Sepolia 배포 주소와 역할 (배포 스크립트가 씀)
│       └── wagmi.js             # 네트워크와 테스트 계정
└── foundry.toml
```

*학습용으로 만든 레포라 실제 서비스에 쓰면 안 됩니다. 법안 내용은 위 기사 기준이고 1차 자료(법안 원문)는 아직 직접 확인하지 않았습니다.*
