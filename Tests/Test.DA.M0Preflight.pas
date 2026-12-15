unit Test.DA.M0Preflight;

interface

uses
  System.SysUtils,
  System.DateUtils,
  System.Types,
  Winapi.Windows,
  DUnitX.TestFramework,
  DeepBase.Gate.Verdict,
  DeepBase.Manifest.Verifier,
  DeepBase.WindowMonitor,
  DeepBase.Desktop.Perception.ColorMatch;

type
  [TestFixture]
  TDAM0PreflightTests = class
  private
    const
      TEST_PUBLIC_KEY_PEM =
        '-----BEGIN PUBLIC KEY-----' + sLineBreak +
        'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsuIGGfRtaQWT2RLNZVXw' + sLineBreak +
        'yJyChWx5cpEGLQEwdjWLyN69sr0FBLwHw+guqpDuc5K7G+8l2PSWbzFtIhQXazUS' + sLineBreak +
        'Y1dSUViR9LXlfN/4gicx8j+Wzrfe+D5ds3p0Vzi2giu6MBTMOQd+DQz1GYmYzYQD' + sLineBreak +
        'G1OqQ+ur0PHzu45L3ttWPjGQz1PDR/88uJKBUu59JH2gSFrY2Hm8FtjvWFUiUP/u' + sLineBreak +
        'Q4Ngf9Z+Jlxz/MhT70ZnrrVZWxFX/9AvkM0AkUBAjdj/yK2MVsPP2WMLDFWbrNm2' + sLineBreak +
        '2BjrU/6oYJm/wkwPxU1NZr3hX1otVbL2yut51BGXZjuGgXNaVAuknaelD4WnHx2w' + sLineBreak +
        'hQIDAQAB' + sLineBreak +
        '-----END PUBLIC KEY-----';

      TEST_SIGNING_KEY_ID = 'release-2026-01';

      TEST_SIGNATURE_BASE64 =
        'eJVy7LQHjhEnupUy7EiyPeM2KRWMenBLNHLAAhkD+bIprXEQ6abpmMeOdxpvJ5ya' +
        'UDsXCIXCQH+286Pwd4kk4wOgSdRjIZq1i90GbXNqEI1VJMj+2OP5G9R+jAwgACn533' +
        'Gor8E/5/6LhRbfcCu9TNiJzLXk643saznwLyFds0hrzaXLBWeFcczPWEQyl+G6L177' +
        '7EDvJRZbMOjkc7/sX5F9AqRQBRvpPipzSReL/zCAssopq74h/brLjximdK2wVnNljCey' +
        '3nwWeP4juCjig7Dp2uR2AWOoTzko+ubxZwB0sNXzSUXiaXN94VLcxrqjv4j/Ve4FXIas' +
        '5d115oq18Q==';

      TEST_MANIFEST_JSON =
        '{' +
        '"artifact_id":"cfg-rules","artifact_type":"rules",' +
        '"version":"1.2.0","schema_version":1,' +
        '"abi":{"major":2,"minor":0},' +
        '"capabilities":["http","grpc"],' +
        '"algorithm":"rsa-sha256","signing_key_id":"release-2026-01",' +
        '"generation":42,' +
        '"issued_at":"2026-08-01T00:00:00Z","expires_at":"2026-12-31T23:59:59Z",' +
        '"signature":"' + TEST_SIGNATURE_BASE64 + '"' +
        '}';
  public
    [Test]
    procedure Test_ManifestVerifier_TwoArgUsesUtc_And_Counterfactual;
    [Test]
    procedure Test_WindowMonitor_GetProcessNameByPID_MatchesCurrentExe;
    [Test]
    procedure Test_WindowMonitor_InvalidPid_ReturnsEmpty;
    [Test]
    procedure Test_ColorMatch_ResolveBitBltRop_IncludesCaptureBlt;
    [Test]
    procedure Test_ColorMatch_EmptyBuffer_Counterfactual;
  end;

implementation

procedure TDAM0PreflightTests.Test_ManifestVerifier_TwoArgUsesUtc_And_Counterfactual;
var
  LVerifier: TManifestVerifier;
  LUtcNow, LExpectedUtc: TDateTime;
  LVerdict: TGateVerdict;
  LMeta: TManifestMetadata;
begin
  LUtcNow := TManifestVerifier.CurrentUtcTime;
  LExpectedUtc := TTimeZone.Local.ToUniversalTime(Now);
  Assert.IsTrue(Abs(LUtcNow - LExpectedUtc) < (5.0 / SecsPerDay),
    'CurrentUtcTime must match local-to-UTC conversion within 5 seconds');

  LVerifier := TManifestVerifier.Create;
  try
    LVerifier.AddTrustedKey(TEST_SIGNING_KEY_ID, TEST_PUBLIC_KEY_PEM);

    // Positive: 2-arg overload uses UTC and approves valid manifest within window
    LVerdict := LVerifier.VerifyManifest(TEST_MANIFEST_JSON, 42);
    Assert.AreEqual(gdApproved, LVerdict.Decision,
      'Two-arg UTC VerifyManifest must approve valid manifest: ' + LVerifier.LastError);

    // Counterfactual 1: future UTC before issued_at must be rejected
    LVerdict := LVerifier.VerifyManifest(TEST_MANIFEST_JSON, 42,
      EncodeDateTime(2026, 7, 31, 23, 59, 0, 0), LMeta);
    Assert.AreEqual(gdRejected, LVerdict.Decision,
      'Manifest not yet valid at UTC timestamp must be rejected');

    // Counterfactual 2: UTC past expires_at must be rejected
    LVerdict := LVerifier.VerifyManifest(TEST_MANIFEST_JSON, 42,
      EncodeDateTime(2027, 1, 1, 0, 0, 1, 0), LMeta);
    Assert.AreEqual(gdRejected, LVerdict.Decision,
      'Expired manifest at UTC timestamp must be rejected');
  finally
    LVerifier.Free;
  end;
end;

procedure TDAM0PreflightTests.Test_WindowMonitor_GetProcessNameByPID_MatchesCurrentExe;
var
  LActual, LExpected: string;
begin
  LActual := TWindowMonitor.GetProcessNameByPID(GetCurrentProcessId);
  LExpected := ExtractFileName(ParamStr(0));
  Assert.IsTrue(LActual <> '', 'GetProcessNameByPID must not return empty for current process');
  Assert.IsTrue(SameText(LActual, LExpected),
    Format('QueryFullProcessImageNameW expected "%s" but got "%s"', [LExpected, LActual]));
end;

procedure TDAM0PreflightTests.Test_WindowMonitor_InvalidPid_ReturnsEmpty;
begin
  Assert.AreEqual('', TWindowMonitor.GetProcessNameByPID(0),
    'PID 0 must return empty string without raising');
  Assert.AreEqual('', TWindowMonitor.GetProcessNameByPID($FFFFFFFF),
    'Non-existent PID must return empty string without raising');
end;

procedure TDAM0PreflightTests.Test_ColorMatch_ResolveBitBltRop_IncludesCaptureBlt;
const
  C_EXPECTED_CAPTUREBLT: DWORD = $40000000;
var
  LRopLayered, LRopPlain: DWORD;
begin
  LRopLayered := TColorMatcher.ResolveBitBltRop(True);
  LRopPlain := TColorMatcher.ResolveBitBltRop(False);

  Assert.AreEqual(DWORD(SRCCOPY or C_EXPECTED_CAPTUREBLT), LRopLayered,
    'ResolveBitBltRop(True) must include SRCCOPY and CAPTUREBLT');
  Assert.AreEqual(DWORD(SRCCOPY), LRopPlain,
    'ResolveBitBltRop(False) must be plain SRCCOPY');
  Assert.AreEqual(DWORD(0), LRopPlain and C_EXPECTED_CAPTUREBLT,
    'Counterfactual: ResolveBitBltRop(False) must NOT set CAPTUREBLT bit');
end;

procedure TDAM0PreflightTests.Test_ColorMatch_EmptyBuffer_Counterfactual;
var
  LEmpty: TPixelBuffer;
begin
  LEmpty := Default(TPixelBuffer);
  Assert.IsFalse(TColorMatcher.CheckColorAt(LEmpty, 0, 0, $00FFFFFF, 30),
    'Empty buffer CheckColorAt must fail closed (False)');
end;

initialization
  TDUnitX.RegisterTestFixture(TDAM0PreflightTests);

end.
