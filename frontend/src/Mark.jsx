// 확인 표시와 X 표시. 글자(✓, ✕) 대신 선으로 그린 아이콘을 쓴다.
function Mark({ ok, size = 12 }) {
  return (
    <svg width={size} height={size} viewBox="0 0 12 12" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      {ok ? <path d="M2.5 6.5l2.5 2.5 4.5-5.5" /> : <path d="M3 3l6 6M9 3l-6 6" />}
    </svg>
  );
}

export default Mark;
