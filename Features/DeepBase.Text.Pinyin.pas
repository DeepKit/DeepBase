unit DeepBase.Text.Pinyin;

{ ============================================================================
  DeepBase.Text.Pinyin - Compact Win32 NLS Pinyin Matcher & Name-Pool Index

  Ported from DeepLaunch/src/Core/PinyinMatcher.pas with L1-WP8B upgrades:
    - Removed 64-char query / 64-token hard limits.
    - Caller-reusable TDbPinyinScratch buffer enables zero heap allocation on
      repeated hot queries (after warm-up sizing).
    - TDbPinyinNamePool indexes ONLY names containing CJK Hanzi ($4E00..$9FA5)
      using flat packed Word syllable indices (~4-6 bytes/token, zero per-char
      TArray<string> allocations) for the <= 100 MB / 1M objects RSS budget.
    - Zero VCL dependency (suitable for DeepIndexSvc.exe static closure).
  ============================================================================ }

interface

uses
  System.SysUtils,
  System.Generics.Collections;

type
  TDbPinyinMatchKind = (
    pmkNone,
    pmkFullExact,
    pmkFullPrefix,
    pmkAcronymExact,
    pmkAcronymPrefix,
    pmkWordBoundaryFull,
    pmkWordBoundaryAcronym,
    pmkPartial
  );

  TDbPinyinToken = record
    SourceStart: Integer;
    SourceLen: Integer;
    IsHanzi: Boolean;
    IsWordStart: Boolean;
    Readings: TArray<string>;
  end;

  TDbPinyinCompiled = record
    InitialsLower: string;
    InitialsMap: TArray<Integer>;
    Tokens: TArray<TDbPinyinToken>;
    HasHanzi: Boolean;
  end;

  // Caller-owned scratch buffer reused across queries (no hot-path heap allocs).
  TDbPinyinScratch = record
    Visited: TArray<Byte>;
    MatchedToks: TArray<Integer>;
    BestToks: TArray<Integer>;
    BestCount: Integer;
    procedure EnsureCapacity(TokCount, QueryLen: Integer);
  end;

  PDbPinyinNamePoolEntry = ^TDbPinyinNamePoolEntry;
  TDbPinyinNamePoolEntry = packed record
    TokenOffset: UInt32;
    TokenCount: UInt16;
    InitOffset: UInt32;
    InitLen: UInt16;
  end;

  PDbPinyinPoolToken = ^TDbPinyinPoolToken;
  TDbPinyinPoolToken = packed record
    SourceStart: UInt16;
    Flags: Byte;      // bit0=IsHanzi, bit1=IsWordStart
    ReadingCount: Byte;
    ReadingOffset: UInt32;
  end;

  // Zero-heap read-only mapped view over flat sorted Pinyin sections (.dbidx v2).
  // NameIds MUST be strictly ascending; zero TDictionary allocated.
  TDbPinyinMappedView = record
    NameIds: PUInt32;
    Entries: PDbPinyinNamePoolEntry;
    Tokens: PDbPinyinPoolToken;
    Readings: System.PWord;
    Initials: PByte;
    EntryCount: UInt32;
    TokenCount: UInt32;
    ReadingCount: UInt32;
    InitialCount: UInt32;
    procedure Clear;
    function IsEmpty: Boolean; inline;
    function FindEntryIndex(NameId: UInt32): Integer;
    function TryFindSequential(NameId: UInt32; var Cursor: UInt32; out EntryIdx: Integer): Boolean;
    function HasEntry(NameId: UInt32): Boolean;
    function InitialsMatchPrefix(NameId: UInt32; const LowerQuery: string): Boolean;
    function MatchEntryIndex(EntryIdx: Integer; const LowerQuery: string;
      var Scratch: TDbPinyinScratch; out MatchKind: TDbPinyinMatchKind): Boolean;
    function MatchNameId(NameId: UInt32; const LowerQuery: string;
      var Scratch: TDbPinyinScratch; out MatchKind: TDbPinyinMatchKind): Boolean;
  end;

  // Compact CJK-only index keyed by NameId (non-Hanzi names are NOT stored).
  // Reading encoding in FReadings:
  //   0..255     -> single ASCII lowercase char byte (0..9, a..z)
  //   1000..1397 -> 1-based index into CSyllableAnchors (+999)
  TDbPinyinNamePool = class
  private
    FEntryMap: TDictionary<UInt32, Integer>;
    FEntries: TArray<TDbPinyinNamePoolEntry>;
    FEntryCount: Integer;
    FTokens: TArray<TDbPinyinPoolToken>;
    FTokenCount: Integer;
    FReadings: TArray<Word>;
    FReadingCount: Integer;
    FInitials: TArray<Byte>;
    FInitialCount: Integer;
    function AddEntrySlot: Integer;
    function AddTokenSlot: Integer;
    function AddReading(Code: Word): UInt32;
    function AddInitial(Ch: Byte): UInt32;
    function GetTokensPtr: PDbPinyinPoolToken;
    function GetReadingsPtr: System.PWord;
    function GetInitialsPtr: PByte;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    procedure TrimExcess;
    function AddName(NameId: UInt32; const Name: string): Boolean;
    function HasEntry(NameId: UInt32): Boolean;
    function TryGetEntryRaw(NameId: UInt32; out Entry: TDbPinyinNamePoolEntry): Boolean;
    function MatchNameId(NameId: UInt32; const LowerQuery: string;
      var Scratch: TDbPinyinScratch; out MatchKind: TDbPinyinMatchKind): Boolean;
    function InitialsMatchPrefix(NameId: UInt32; const LowerQuery: string): Boolean;
    property EntryCount: Integer read FEntryCount;
    property TokenCount: Integer read FTokenCount;
    property ReadingCount: Integer read FReadingCount;
    property InitialCount: Integer read FInitialCount;
    property TokensPtr: PDbPinyinPoolToken read GetTokensPtr;
    property ReadingsPtr: System.PWord read GetReadingsPtr;
    property InitialsPtr: PByte read GetInitialsPtr;
  end;

procedure EnsurePinyinReady;
function ContainsHanzi(const AText: string): Boolean;
function TryGetPinyinInitial(const AChar: Char; out AInitial: Char): Boolean;
function GetPinyinInitials(const AText: string): string;
function GetPinyinSyllables(const AChar: Char): TArray<string>;
function CompilePinyinText(const AText: string): TDbPinyinCompiled;
function MatchPinyinTokensScratch(const ALowerQuery: string;
  const ACompiled: TDbPinyinCompiled; var Scratch: TDbPinyinScratch;
  out AMatchKind: TDbPinyinMatchKind): Boolean;
function MatchPinyinTokens(const ALowerQuery: string;
  const ACompiled: TDbPinyinCompiled; out AMatchKind: TDbPinyinMatchKind;
  out AMatchIndices: TArray<Integer>): Boolean;

implementation

uses
  Winapi.Windows, System.Math, System.SyncObjs;

const
  CFirstHanzi = $4E00;
  CLastHanzi = $9FA5;
  CSyllableCodeBase = 1000;
  CTokFlagHanzi = $01;
  CTokFlagWordStart = $02;

type
  TSortKeyBuf = array[0..31] of Byte;

  TAnchorEntry = record
    CodePoint: Word;
    Syllable: ShortString;
  end;

  TAnchorKey = record
    Key: TSortKeyBuf;
    Len: Integer;
    SyllableIdx: Word;
  end;

  TPolyEntry = record
    CodePoint: Word;
    Syllables: ShortString;
  end;

  TPolyIdxArray = array[0..3] of Word;

const
  CSyllableAnchors: array[0..397] of TAnchorEntry = (
    (CodePoint: $963F; Syllable: 'a'), (CodePoint: $54CE; Syllable: 'ai'), (CodePoint: $5B89; Syllable: 'an'), (CodePoint: $80AE; Syllable: 'ang'), (CodePoint: $51F9; Syllable: 'ao'),
    (CodePoint: $516B; Syllable: 'ba'), (CodePoint: $767D; Syllable: 'bai'), (CodePoint: $73ED; Syllable: 'ban'), (CodePoint: $90A6; Syllable: 'bang'), (CodePoint: $5305; Syllable: 'bao'),
    (CodePoint: $676F; Syllable: 'bei'), (CodePoint: $5954; Syllable: 'ben'), (CodePoint: $5D29; Syllable: 'beng'), (CodePoint: $903C; Syllable: 'bi'), (CodePoint: $8FB9; Syllable: 'bian'),
    (CodePoint: $6807; Syllable: 'biao'), (CodePoint: $618B; Syllable: 'bie'), (CodePoint: $5BBE; Syllable: 'bin'), (CodePoint: $51B0; Syllable: 'bing'), (CodePoint: $62E8; Syllable: 'bo'),
    (CodePoint: $4E0D; Syllable: 'bu'), (CodePoint: $64E6; Syllable: 'ca'), (CodePoint: $731C; Syllable: 'cai'), (CodePoint: $9910; Syllable: 'can'), (CodePoint: $4ED3; Syllable: 'cang'),
    (CodePoint: $64CD; Syllable: 'cao'), (CodePoint: $518C; Syllable: 'ce'), (CodePoint: $5C91; Syllable: 'cen'), (CodePoint: $5C42; Syllable: 'ceng'), (CodePoint: $63D2; Syllable: 'cha'),
    (CodePoint: $62C6; Syllable: 'chai'), (CodePoint: $6400; Syllable: 'chan'), (CodePoint: $660C; Syllable: 'chang'), (CodePoint: $6284; Syllable: 'chao'), (CodePoint: $8F66; Syllable: 'che'),
    (CodePoint: $81E3; Syllable: 'chen'), (CodePoint: $6491; Syllable: 'cheng'), (CodePoint: $5403; Syllable: 'chi'), (CodePoint: $5145; Syllable: 'chong'), (CodePoint: $62BD; Syllable: 'chou'),
    (CodePoint: $51FA; Syllable: 'chu'), (CodePoint: $8E39; Syllable: 'chuai'), (CodePoint: $5DDD; Syllable: 'chuan'), (CodePoint: $7A97; Syllable: 'chuang'), (CodePoint: $5439; Syllable: 'chui'),
    (CodePoint: $6625; Syllable: 'chun'), (CodePoint: $6233; Syllable: 'chuo'), (CodePoint: $75B5; Syllable: 'ci'), (CodePoint: $4ECE; Syllable: 'cong'), (CodePoint: $51D1; Syllable: 'cou'),
    (CodePoint: $7C97; Syllable: 'cu'), (CodePoint: $7A9C; Syllable: 'cuan'), (CodePoint: $50AC; Syllable: 'cui'), (CodePoint: $6751; Syllable: 'cun'), (CodePoint: $6413; Syllable: 'cuo'),
    (CodePoint: $642D; Syllable: 'da'), (CodePoint: $5446; Syllable: 'dai'), (CodePoint: $4E39; Syllable: 'dan'), (CodePoint: $5F53; Syllable: 'dang'), (CodePoint: $5200; Syllable: 'dao'),
    (CodePoint: $5F97; Syllable: 'de'), (CodePoint: $706F; Syllable: 'deng'), (CodePoint: $4F4E; Syllable: 'di'), (CodePoint: $6382; Syllable: 'dian'), (CodePoint: $5201; Syllable: 'diao'),
    (CodePoint: $7239; Syllable: 'die'), (CodePoint: $4E01; Syllable: 'ding'), (CodePoint: $4E22; Syllable: 'diu'), (CodePoint: $4E1C; Syllable: 'dong'), (CodePoint: $515C; Syllable: 'dou'),
    (CodePoint: $7763; Syllable: 'du'), (CodePoint: $7AEF; Syllable: 'duan'), (CodePoint: $5806; Syllable: 'dui'), (CodePoint: $6566; Syllable: 'dun'), (CodePoint: $591A; Syllable: 'duo'),
    (CodePoint: $59B8; Syllable: 'e'), (CodePoint: $6069; Syllable: 'en'), (CodePoint: $800C; Syllable: 'er'), (CodePoint: $53D1; Syllable: 'fa'), (CodePoint: $5E06; Syllable: 'fan'),
    (CodePoint: $65B9; Syllable: 'fang'), (CodePoint: $98DE; Syllable: 'fei'), (CodePoint: $5206; Syllable: 'fen'), (CodePoint: $98CE; Syllable: 'feng'), (CodePoint: $5426; Syllable: 'fou'),
    (CodePoint: $592B; Syllable: 'fu'), (CodePoint: $65EE; Syllable: 'ga'), (CodePoint: $8BE5; Syllable: 'gai'), (CodePoint: $611F; Syllable: 'gan'), (CodePoint: $5188; Syllable: 'gang'),
    (CodePoint: $9AD8; Syllable: 'gao'), (CodePoint: $6208; Syllable: 'ge'), (CodePoint: $7ED9; Syllable: 'gei'), (CodePoint: $6839; Syllable: 'gen'), (CodePoint: $66F4; Syllable: 'geng'),
    (CodePoint: $5DE5; Syllable: 'gong'), (CodePoint: $52FE; Syllable: 'gou'), (CodePoint: $4F30; Syllable: 'gu'), (CodePoint: $74DC; Syllable: 'gua'), (CodePoint: $4E56; Syllable: 'guai'),
    (CodePoint: $5173; Syllable: 'guan'), (CodePoint: $5149; Syllable: 'guang'), (CodePoint: $5F52; Syllable: 'gui'), (CodePoint: $68CD; Syllable: 'gun'), (CodePoint: $9505; Syllable: 'guo'),
    (CodePoint: $54C8; Syllable: 'ha'), (CodePoint: $5B69; Syllable: 'hai'), (CodePoint: $9163; Syllable: 'han'), (CodePoint: $592F; Syllable: 'hang'), (CodePoint: $84BF; Syllable: 'hao'),
    (CodePoint: $5475; Syllable: 'he'), (CodePoint: $9ED1; Syllable: 'hei'), (CodePoint: $75D5; Syllable: 'hen'), (CodePoint: $4EA8; Syllable: 'heng'), (CodePoint: $8F70; Syllable: 'hong'),
    (CodePoint: $4FAF; Syllable: 'hou'), (CodePoint: $547C; Syllable: 'hu'), (CodePoint: $82B1; Syllable: 'hua'), (CodePoint: $6000; Syllable: 'huai'), (CodePoint: $6B22; Syllable: 'huan'),
    (CodePoint: $8352; Syllable: 'huang'), (CodePoint: $7070; Syllable: 'hui'), (CodePoint: $660F; Syllable: 'hun'), (CodePoint: $8C41; Syllable: 'huo'), (CodePoint: $8BA5; Syllable: 'ji'),
    (CodePoint: $52A0; Syllable: 'jia'), (CodePoint: $5C16; Syllable: 'jian'), (CodePoint: $6C5F; Syllable: 'jiang'), (CodePoint: $4EA4; Syllable: 'jiao'), (CodePoint: $9636; Syllable: 'jie'),
    (CodePoint: $5DFE; Syllable: 'jin'), (CodePoint: $4EAC; Syllable: 'jing'), (CodePoint: $70AF; Syllable: 'jiong'), (CodePoint: $7EA0; Syllable: 'jiu'), (CodePoint: $62D8; Syllable: 'ju'),
    (CodePoint: $6350; Syllable: 'juan'), (CodePoint: $6485; Syllable: 'jue'), (CodePoint: $519B; Syllable: 'jun'), (CodePoint: $5580; Syllable: 'ka'), (CodePoint: $5F00; Syllable: 'kai'),
    (CodePoint: $520A; Syllable: 'kan'), (CodePoint: $5EB7; Syllable: 'kang'), (CodePoint: $8003; Syllable: 'kao'), (CodePoint: $82DB; Syllable: 'ke'), (CodePoint: $80AF; Syllable: 'ken'),
    (CodePoint: $5751; Syllable: 'keng'), (CodePoint: $7A7A; Syllable: 'kong'), (CodePoint: $62A0; Syllable: 'kou'), (CodePoint: $67AF; Syllable: 'ku'), (CodePoint: $5938; Syllable: 'kua'),
    (CodePoint: $5757; Syllable: 'kuai'), (CodePoint: $5BBD; Syllable: 'kuan'), (CodePoint: $5321; Syllable: 'kuang'), (CodePoint: $4E8F; Syllable: 'kui'), (CodePoint: $5764; Syllable: 'kun'),
    (CodePoint: $6269; Syllable: 'kuo'), (CodePoint: $5783; Syllable: 'la'), (CodePoint: $6765; Syllable: 'lai'), (CodePoint: $5170; Syllable: 'lan'), (CodePoint: $72FC; Syllable: 'lang'),
    (CodePoint: $635E; Syllable: 'lao'), (CodePoint: $52D2; Syllable: 'le'), (CodePoint: $96F7; Syllable: 'lei'), (CodePoint: $68F1; Syllable: 'leng'), (CodePoint: $54E9; Syllable: 'li'),
    (CodePoint: $4FE9; Syllable: 'lia'), (CodePoint: $8FDE; Syllable: 'lian'), (CodePoint: $51C9; Syllable: 'liang'), (CodePoint: $64A9; Syllable: 'liao'), (CodePoint: $5217; Syllable: 'lie'),
    (CodePoint: $62CE; Syllable: 'lin'), (CodePoint: $94C3; Syllable: 'ling'), (CodePoint: $6E9C; Syllable: 'liu'), (CodePoint: $9F99; Syllable: 'long'), (CodePoint: $697C; Syllable: 'lou'),
    (CodePoint: $5362; Syllable: 'lu'), (CodePoint: $5CE6; Syllable: 'luan'), (CodePoint: $62A1; Syllable: 'lun'), (CodePoint: $7F57; Syllable: 'luo'), (CodePoint: $9A74; Syllable: 'lv'),
    (CodePoint: $7565; Syllable: 'lve'), (CodePoint: $5988; Syllable: 'ma'), (CodePoint: $57CB; Syllable: 'mai'), (CodePoint: $86EE; Syllable: 'man'), (CodePoint: $5FD9; Syllable: 'mang'),
    (CodePoint: $732B; Syllable: 'mao'), (CodePoint: $4E48; Syllable: 'me'), (CodePoint: $7709; Syllable: 'mei'), (CodePoint: $95E8; Syllable: 'men'), (CodePoint: $840C; Syllable: 'meng'),
    (CodePoint: $772F; Syllable: 'mi'), (CodePoint: $7720; Syllable: 'mian'), (CodePoint: $82D7; Syllable: 'miao'), (CodePoint: $706D; Syllable: 'mie'), (CodePoint: $6C11; Syllable: 'min'),
    (CodePoint: $540D; Syllable: 'ming'), (CodePoint: $8C2C; Syllable: 'miu'), (CodePoint: $6478; Syllable: 'mo'), (CodePoint: $8C0B; Syllable: 'mou'), (CodePoint: $6BCD; Syllable: 'mu'),
    (CodePoint: $62FF; Syllable: 'na'), (CodePoint: $4E43; Syllable: 'nai'), (CodePoint: $5357; Syllable: 'nan'), (CodePoint: $56CA; Syllable: 'nang'), (CodePoint: $6320; Syllable: 'nao'),
    (CodePoint: $5462; Syllable: 'ne'), (CodePoint: $5185; Syllable: 'nei'), (CodePoint: $5AE9; Syllable: 'nen'), (CodePoint: $80FD; Syllable: 'neng'), (CodePoint: $59AE; Syllable: 'ni'),
    (CodePoint: $62C8; Syllable: 'nian'), (CodePoint: $5A18; Syllable: 'niang'), (CodePoint: $9E1F; Syllable: 'niao'), (CodePoint: $634F; Syllable: 'nie'), (CodePoint: $60A8; Syllable: 'nin'),
    (CodePoint: $5B81; Syllable: 'ning'), (CodePoint: $725B; Syllable: 'niu'), (CodePoint: $519C; Syllable: 'nong'), (CodePoint: $5974; Syllable: 'nu'), (CodePoint: $6696; Syllable: 'nuan'),
    (CodePoint: $8650; Syllable: 'nve'), (CodePoint: $632A; Syllable: 'nuo'), (CodePoint: $5973; Syllable: 'nv'), (CodePoint: $54E6; Syllable: 'o'), (CodePoint: $6B27; Syllable: 'ou'),
    (CodePoint: $8DB4; Syllable: 'pa'), (CodePoint: $62CD; Syllable: 'pai'), (CodePoint: $6F58; Syllable: 'pan'), (CodePoint: $4E53; Syllable: 'pang'), (CodePoint: $629B; Syllable: 'pao'),
    (CodePoint: $5478; Syllable: 'pei'), (CodePoint: $55B7; Syllable: 'pen'), (CodePoint: $70F9; Syllable: 'peng'), (CodePoint: $6279; Syllable: 'pi'), (CodePoint: $504F; Syllable: 'pian'),
    (CodePoint: $98D8; Syllable: 'piao'), (CodePoint: $6487; Syllable: 'pie'), (CodePoint: $62FC; Syllable: 'pin'), (CodePoint: $4E52; Syllable: 'ping'), (CodePoint: $5761; Syllable: 'po'),
    (CodePoint: $5256; Syllable: 'pou'), (CodePoint: $6251; Syllable: 'pu'), (CodePoint: $4E03; Syllable: 'qi'), (CodePoint: $6390; Syllable: 'qia'), (CodePoint: $5343; Syllable: 'qian'),
    (CodePoint: $8154; Syllable: 'qiang'), (CodePoint: $6572; Syllable: 'qiao'), (CodePoint: $5207; Syllable: 'qie'), (CodePoint: $4EB2; Syllable: 'qin'), (CodePoint: $9752; Syllable: 'qing'),
    (CodePoint: $7A77; Syllable: 'qiong'), (CodePoint: $79CB; Syllable: 'qiu'), (CodePoint: $533A; Syllable: 'qu'), (CodePoint: $5708; Syllable: 'quan'), (CodePoint: $7F3A; Syllable: 'que'),
    (CodePoint: $7FA4; Syllable: 'qun'), (CodePoint: $7136; Syllable: 'ran'), (CodePoint: $74E4; Syllable: 'rang'), (CodePoint: $9976; Syllable: 'rao'), (CodePoint: $60F9; Syllable: 're'),
    (CodePoint: $4EBA; Syllable: 'ren'), (CodePoint: $6254; Syllable: 'reng'), (CodePoint: $65E5; Syllable: 'ri'), (CodePoint: $620E; Syllable: 'rong'), (CodePoint: $67D4; Syllable: 'rou'),
    (CodePoint: $5982; Syllable: 'ru'), (CodePoint: $8F6F; Syllable: 'ruan'), (CodePoint: $854A; Syllable: 'rui'), (CodePoint: $95F0; Syllable: 'run'), (CodePoint: $82E5; Syllable: 'ruo'),
    (CodePoint: $6492; Syllable: 'sa'), (CodePoint: $585E; Syllable: 'sai'), (CodePoint: $4E09; Syllable: 'san'), (CodePoint: $6851; Syllable: 'sang'), (CodePoint: $6414; Syllable: 'sao'),
    (CodePoint: $8272; Syllable: 'se'), (CodePoint: $68EE; Syllable: 'sen'), (CodePoint: $50E7; Syllable: 'seng'), (CodePoint: $6740; Syllable: 'sha'), (CodePoint: $7B5B; Syllable: 'shai'),
    (CodePoint: $5C71; Syllable: 'shan'), (CodePoint: $4F24; Syllable: 'shang'), (CodePoint: $68A2; Syllable: 'shao'), (CodePoint: $5962; Syllable: 'she'), (CodePoint: $8C01; Syllable: 'shei'),
    (CodePoint: $7533; Syllable: 'shen'), (CodePoint: $5347; Syllable: 'sheng'), (CodePoint: $5C38; Syllable: 'shi'), (CodePoint: $6536; Syllable: 'shou'), (CodePoint: $4E66; Syllable: 'shu'),
    (CodePoint: $5237; Syllable: 'shua'), (CodePoint: $8870; Syllable: 'shuai'), (CodePoint: $6813; Syllable: 'shuan'), (CodePoint: $53CC; Syllable: 'shuang'), (CodePoint: $6C34; Syllable: 'shui'),
    (CodePoint: $987A; Syllable: 'shun'), (CodePoint: $8BF4; Syllable: 'shuo'), (CodePoint: $53F8; Syllable: 'si'), (CodePoint: $677E; Syllable: 'song'), (CodePoint: $641C; Syllable: 'sou'),
    (CodePoint: $82CF; Syllable: 'su'), (CodePoint: $9178; Syllable: 'suan'), (CodePoint: $867D; Syllable: 'sui'), (CodePoint: $5B59; Syllable: 'sun'), (CodePoint: $5506; Syllable: 'suo'),
    (CodePoint: $4ED6; Syllable: 'ta'), (CodePoint: $80CE; Syllable: 'tai'), (CodePoint: $574D; Syllable: 'tan'), (CodePoint: $6C64; Syllable: 'tang'), (CodePoint: $6D9B; Syllable: 'tao'),
    (CodePoint: $5FD2; Syllable: 'te'), (CodePoint: $75BC; Syllable: 'teng'), (CodePoint: $68AF; Syllable: 'ti'), (CodePoint: $5929; Syllable: 'tian'), (CodePoint: $6311; Syllable: 'tiao'),
    (CodePoint: $5E16; Syllable: 'tie'), (CodePoint: $5385; Syllable: 'ting'), (CodePoint: $901A; Syllable: 'tong'), (CodePoint: $5077; Syllable: 'tou'), (CodePoint: $51F8; Syllable: 'tu'),
    (CodePoint: $6E4D; Syllable: 'tuan'), (CodePoint: $63A8; Syllable: 'tui'), (CodePoint: $541E; Syllable: 'tun'), (CodePoint: $6258; Syllable: 'tuo'), (CodePoint: $6316; Syllable: 'wa'),
    (CodePoint: $6B6A; Syllable: 'wai'), (CodePoint: $5F2F; Syllable: 'wan'), (CodePoint: $6C6A; Syllable: 'wang'), (CodePoint: $5371; Syllable: 'wei'), (CodePoint: $6E29; Syllable: 'wen'),
    (CodePoint: $7FC1; Syllable: 'weng'), (CodePoint: $7A9D; Syllable: 'wo'), (CodePoint: $4E4C; Syllable: 'wu'), (CodePoint: $5915; Syllable: 'xi'), (CodePoint: $778E; Syllable: 'xia'),
    (CodePoint: $5148; Syllable: 'xian'), (CodePoint: $4E61; Syllable: 'xiang'), (CodePoint: $5BB5; Syllable: 'xiao'), (CodePoint: $6B47; Syllable: 'xie'), (CodePoint: $5FC3; Syllable: 'xin'),
    (CodePoint: $661F; Syllable: 'xing'), (CodePoint: $51F6; Syllable: 'xiong'), (CodePoint: $4F11; Syllable: 'xiu'), (CodePoint: $987B; Syllable: 'xu'), (CodePoint: $5BA3; Syllable: 'xuan'),
    (CodePoint: $5B66; Syllable: 'xue'), (CodePoint: $52CB; Syllable: 'xun'), (CodePoint: $4E2B; Syllable: 'ya'), (CodePoint: $6DF9; Syllable: 'yan'), (CodePoint: $592E; Syllable: 'yang'),
    (CodePoint: $9080; Syllable: 'yao'), (CodePoint: $8036; Syllable: 'ye'), (CodePoint: $4E00; Syllable: 'yi'), (CodePoint: $56E0; Syllable: 'yin'), (CodePoint: $5E94; Syllable: 'ying'),
    (CodePoint: $54DF; Syllable: 'yo'), (CodePoint: $62E5; Syllable: 'yong'), (CodePoint: $4F18; Syllable: 'you'), (CodePoint: $8FC2; Syllable: 'yu'), (CodePoint: $51A4; Syllable: 'yuan'),
    (CodePoint: $66F0; Syllable: 'yue'), (CodePoint: $6655; Syllable: 'yun'), (CodePoint: $531D; Syllable: 'za'), (CodePoint: $707E; Syllable: 'zai'), (CodePoint: $7C2A; Syllable: 'zan'),
    (CodePoint: $8D43; Syllable: 'zang'), (CodePoint: $906D; Syllable: 'zao'), (CodePoint: $5219; Syllable: 'ze'), (CodePoint: $8D3C; Syllable: 'zei'), (CodePoint: $600E; Syllable: 'zen'),
    (CodePoint: $589E; Syllable: 'zeng'), (CodePoint: $6E23; Syllable: 'zha'), (CodePoint: $6458; Syllable: 'zhai'), (CodePoint: $6CBE; Syllable: 'zhan'), (CodePoint: $5F20; Syllable: 'zhang'),
    (CodePoint: $62DB; Syllable: 'zhao'), (CodePoint: $906E; Syllable: 'zhe'), (CodePoint: $771F; Syllable: 'zhen'), (CodePoint: $4E89; Syllable: 'zheng'), (CodePoint: $4E4B; Syllable: 'zhi'),
    (CodePoint: $4E2D; Syllable: 'zhong'), (CodePoint: $5DDE; Syllable: 'zhou'), (CodePoint: $6731; Syllable: 'zhu'), (CodePoint: $6293; Syllable: 'zhua'), (CodePoint: $62FD; Syllable: 'zhuai'),
    (CodePoint: $4E13; Syllable: 'zhuan'), (CodePoint: $5E84; Syllable: 'zhuang'), (CodePoint: $8FFD; Syllable: 'zhui'), (CodePoint: $8C06; Syllable: 'zhun'), (CodePoint: $684C; Syllable: 'zhuo'),
    (CodePoint: $5179; Syllable: 'zi'), (CodePoint: $5B97; Syllable: 'zong'), (CodePoint: $90B9; Syllable: 'zou'), (CodePoint: $79DF; Syllable: 'zu'), (CodePoint: $94BB; Syllable: 'zuan'),
    (CodePoint: $5634; Syllable: 'zui'), (CodePoint: $5C0A; Syllable: 'zun'), (CodePoint: $6628; Syllable: 'zuo')
  );

  CPolyphones: array[0..49] of TPolyEntry = (
    (CodePoint: $91CD; Syllables: 'zhong,chong'), (CodePoint: $4E50; Syllables: 'le,yue'), (CodePoint: $5730; Syllables: 'di,de'), (CodePoint: $957F; Syllables: 'chang,zhang'),
    (CodePoint: $90FD; Syllables: 'du,dou'), (CodePoint: $884C; Syllables: 'hang,xing'), (CodePoint: $8C03; Syllables: 'diao,tiao'), (CodePoint: $5F39; Syllables: 'dan,tan'),
    (CodePoint: $4F20; Syllables: 'chuan,zhuan'), (CodePoint: $6570; Syllables: 'shu,shuo'), (CodePoint: $89E3; Syllables: 'jie,xie'), (CodePoint: $5C4F; Syllables: 'ping,bing'),
    (CodePoint: $8FD8; Syllables: 'hai,huan'), (CodePoint: $5361; Syllables: 'ka,qia'), (CodePoint: $7701; Syllables: 'sheng,xing'), (CodePoint: $76DB; Syllables: 'sheng,cheng'),
    (CodePoint: $7387; Syllables: 'lv,shuai'), (CodePoint: $6821; Syllables: 'jiao,xiao'), (CodePoint: $85CF; Syllables: 'cang,zang'), (CodePoint: $5DEE; Syllables: 'cha,chai'),
    (CodePoint: $671D; Syllables: 'chao,zhao'), (CodePoint: $5355; Syllables: 'dan,shan'), (CodePoint: $5EA6; Syllables: 'du,duo'), (CodePoint: $89D2; Syllables: 'jiao,jue'),
    (CodePoint: $6A21; Syllables: 'mo,mu'), (CodePoint: $533A; Syllables: 'qu,ou'), (CodePoint: $5708; Syllables: 'quan,juan'), (CodePoint: $5BBF; Syllables: 'su,xiu'),
    (CodePoint: $5408; Syllables: 'he,ge'), (CodePoint: $548C; Syllables: 'he,huo'), (CodePoint: $5F97; Syllables: 'de,dei'), (CodePoint: $4F1A; Syllables: 'hui,kuai'),
    (CodePoint: $7CFB; Syllables: 'xi,ji'), (CodePoint: $53C2; Syllables: 'can,cen,shen'), (CodePoint: $67E5; Syllables: 'cha,zha'), (CodePoint: $843D; Syllables: 'luo,la'),
    (CodePoint: $6CA1; Syllables: 'mei,mo'), (CodePoint: $8272; Syllables: 'se,shai'), (CodePoint: $4FBF; Syllables: 'bian,pian'), (CodePoint: $8584; Syllables: 'bao,bo'),
    (CodePoint: $7740; Syllables: 'zhe,zhao'), (CodePoint: $963F; Syllables: 'a,e'), (CodePoint: $66FE; Syllables: 'ceng,zeng'), (CodePoint: $79F0; Syllables: 'cheng,chen'),
    (CodePoint: $79D8; Syllables: 'mi,bi'), (CodePoint: $54EA; Syllables: 'na,nei'), (CodePoint: $70AE; Syllables: 'pao,bao'), (CodePoint: $5947; Syllables: 'qi,ji'),
    (CodePoint: $5F3A; Syllables: 'qiang,jiang'), (CodePoint: $8BF4; Syllables: 'shuo,shui')
  );

var
  GSyllableLUT: array[CFirstHanzi..CLastHanzi] of Word;
  GPolyMap: array[CFirstHanzi..CLastHanzi] of ShortInt;
  GPolyCodes: array[0..High(CPolyphones)] of TPolyIdxArray;
  GPolyCodeCounts: array[0..High(CPolyphones)] of Byte;
  GLutReady: Integer = 0;
  GLutLock: TObject = nil;

function BuildZhCnSortKey(AChar: WideChar; out AKey: TSortKeyBuf): Integer; inline;
begin
  FillChar(AKey, SizeOf(AKey), 0);
  Result := LCMapStringEx('zh-CN', LCMAP_SORTKEY, @AChar, 1,
    LPWSTR(@AKey[0]), SizeOf(AKey), nil, nil, 0);
end;

function CompareSortKeys(const A, B: TSortKeyBuf; ALenA, ALenB: Integer): Integer;
var
  I, LMinLen: Integer;
begin
  LMinLen := Min(ALenA, ALenB);
  for I := 0 to LMinLen - 1 do
    if A[I] <> B[I] then
      Exit(Integer(A[I]) - Integer(B[I]));
  Result := ALenA - ALenB;
end;

function FindSyllableCode(const ASyl: ShortString): Word;
var
  I: Integer;
begin
  for I := Low(CSyllableAnchors) to High(CSyllableAnchors) do
    if CSyllableAnchors[I].Syllable = ASyl then
      Exit(Word(CSyllableCodeBase + I));
  Result := 0;
end;

procedure EnsurePinyinReady;
var
  LAnchors: array[0..High(CSyllableAnchors)] of TAnchorKey;
  LCharKey: TSortKeyBuf;
  LCharKeyLen: Integer;
  I, J, LCode, LLo, LHi, LMid: Integer;
  LSylIdx: Word;
  LStr, LPart: string;
  LParts: TArray<string>;
begin
  if TInterlocked.CompareExchange(GLutReady, 0, 0) <> 0 then
    Exit;

  TMonitor.Enter(GLutLock);
  try
    if TInterlocked.CompareExchange(GLutReady, 0, 0) <> 0 then
      Exit;

    FillChar(GSyllableLUT, SizeOf(GSyllableLUT), 0);
    FillChar(GPolyMap, SizeOf(GPolyMap), $FF);
    FillChar(GPolyCodes, SizeOf(GPolyCodes), 0);
    FillChar(GPolyCodeCounts, SizeOf(GPolyCodeCounts), 0);

    for I := Low(CPolyphones) to High(CPolyphones) do
    begin
      LCode := CPolyphones[I].CodePoint;
      if (LCode >= CFirstHanzi) and (LCode <= CLastHanzi) then
        GPolyMap[LCode] := ShortInt(I);
      LStr := string(CPolyphones[I].Syllables);
      LParts := LStr.Split([',']);
      for J := 0 to Min(High(LParts), 3) do
      begin
        LPart := LParts[J];
        LSylIdx := FindSyllableCode(ShortString(LPart));
        if LSylIdx <> 0 then
        begin
          GPolyCodes[I][GPolyCodeCounts[I]] := LSylIdx;
          Inc(GPolyCodeCounts[I]);
        end;
      end;
    end;

    for I := Low(CSyllableAnchors) to High(CSyllableAnchors) do
    begin
      LAnchors[I].Len := BuildZhCnSortKey(WideChar(CSyllableAnchors[I].CodePoint), LAnchors[I].Key);
      LAnchors[I].SyllableIdx := Word(I + 1);
      if LAnchors[I].Len <= 0 then
      begin
        TInterlocked.Exchange(GLutReady, 1);
        Exit;
      end;
    end;

    for LCode := CFirstHanzi to CLastHanzi do
    begin
      LCharKeyLen := BuildZhCnSortKey(WideChar(LCode), LCharKey);
      if LCharKeyLen <= 0 then
        Continue;
      LLo := 0;
      LHi := High(LAnchors);
      LSylIdx := 0;
      while LLo <= LHi do
      begin
        LMid := (LLo + LHi) shr 1;
        if CompareSortKeys(LCharKey, LAnchors[LMid].Key, LCharKeyLen, LAnchors[LMid].Len) >= 0 then
        begin
          LSylIdx := LAnchors[LMid].SyllableIdx;
          LLo := LMid + 1;
        end
        else
          LHi := LMid - 1;
      end;
      GSyllableLUT[LCode] := LSylIdx;
    end;

    TInterlocked.Exchange(GLutReady, 1);
  finally
    TMonitor.Exit(GLutLock);
  end;
end;

function IsHanChar(AChar: Char): Boolean; inline;
begin
  Result := (Ord(AChar) >= CFirstHanzi) and (Ord(AChar) <= CLastHanzi);
end;

function IsAsciiWordChar(AChar: Char): Boolean; inline;
begin
  Result := CharInSet(AChar, ['0'..'9', 'a'..'z', 'A'..'Z']);
end;

function ContainsHanzi(const AText: string): Boolean;
var
  I: Integer;
begin
  for I := 1 to Length(AText) do
    if IsHanChar(AText[I]) then
      Exit(True);
  Result := False;
end;

function KindRank(AKind: TDbPinyinMatchKind): Integer; inline;
begin
  case AKind of
    pmkFullExact:           Result := 7;
    pmkAcronymExact:        Result := 6;
    pmkFullPrefix:          Result := 5;
    pmkAcronymPrefix:       Result := 4;
    pmkWordBoundaryFull:    Result := 3;
    pmkWordBoundaryAcronym: Result := 2;
    pmkPartial:             Result := 1;
  else
    Result := 0;
  end;
end;

function ClassifyMatch(AStart, AEndTok, ATokCount: Integer;
  AEndIsWordStart, AUsedFull, APartialTail: Boolean): TDbPinyinMatchKind;
begin
  if AStart = 0 then
  begin
    if (AEndTok = ATokCount - 1) and (not APartialTail) then
    begin
      if AUsedFull then Result := pmkFullExact else Result := pmkAcronymExact;
    end
    else if AUsedFull or APartialTail then
      Result := pmkFullPrefix
    else
      Result := pmkAcronymPrefix;
  end
  else if AEndIsWordStart then
  begin
    if AUsedFull or APartialTail then
      Result := pmkWordBoundaryFull
    else
      Result := pmkWordBoundaryAcronym;
  end
  else if AUsedFull or APartialTail then
    Result := pmkPartial
  else
    Result := pmkNone;
end;

function IsValidQuery(const ALowerQuery: string): Boolean;
var
  I: Integer;
begin
  if ALowerQuery = '' then
    Exit(False);
  for I := 1 to Length(ALowerQuery) do
    if not CharInSet(ALowerQuery[I], ['a'..'z', '0'..'9']) then
      Exit(False);
  Result := True;
end;

function ReadingMatchesAtShort(const AReading: ShortString;
  const ALowerQuery: string; AQPos, AQLen: Integer): Boolean; inline;
var
  K, LRLen: Integer;
begin
  LRLen := Length(AReading);
  if (LRLen = 0) or (AQPos + LRLen - 1 > AQLen) then
    Exit(False);
  for K := 1 to LRLen do
    if Ord(ALowerQuery[AQPos + K - 1]) <> Ord(AReading[K]) then
      Exit(False);
  Result := True;
end;

function PartialReadingMatchesEndShort(const AReading: ShortString;
  const ALowerQuery: string; AQPos, AQLen: Integer): Boolean; inline;
var
  LRem, K: Integer;
begin
  LRem := AQLen - AQPos + 1;
  if (LRem <= 1) or (LRem >= Length(AReading)) then
    Exit(False);
  for K := 1 to LRem do
    if Ord(ALowerQuery[AQPos + K - 1]) <> Ord(AReading[K]) then
      Exit(False);
  Result := True;
end;

function ReadingMatchesAtStr(const AReading, ALowerQuery: string;
  AQPos, AQLen: Integer): Boolean; inline;
var
  K, LRLen: Integer;
begin
  LRLen := Length(AReading);
  if (LRLen = 0) or (AQPos + LRLen - 1 > AQLen) then
    Exit(False);
  for K := 1 to LRLen do
    if ALowerQuery[AQPos + K - 1] <> AReading[K] then
      Exit(False);
  Result := True;
end;

function PartialReadingMatchesEndStr(const AReading, ALowerQuery: string;
  AQPos, AQLen: Integer): Boolean; inline;
var
  LRem, K: Integer;
begin
  LRem := AQLen - AQPos + 1;
  if (LRem <= 1) or (LRem >= Length(AReading)) then
    Exit(False);
  for K := 1 to LRem do
    if ALowerQuery[AQPos + K - 1] <> AReading[K] then
      Exit(False);
  Result := True;
end;

{ TDbPinyinScratch }

procedure TDbPinyinScratch.EnsureCapacity(TokCount, QueryLen: Integer);
var
  NeedVis, CurLen, NewLen: Integer;
begin
  NeedVis := TokCount * QueryLen * 4;
  CurLen := Length(Visited);
  if NeedVis > CurLen then
  begin
    NewLen := Max(NeedVis, CurLen * 2);
    if NewLen < 256 then
      NewLen := 256;
    SetLength(Visited, NewLen);
  end;
  CurLen := Length(MatchedToks);
  if TokCount > CurLen then
  begin
    NewLen := Max(TokCount, CurLen * 2);
    if NewLen < 64 then
      NewLen := 64;
    SetLength(MatchedToks, NewLen);
    SetLength(BestToks, NewLen);
  end;
  BestCount := 0;
end;

{ Standalone helpers }

function GetPinyinSyllables(const AChar: Char): TArray<string>;
var
  LCode, LPolyIdx, I: Integer;
  LSylIdx: Word;
begin
  LCode := Ord(AChar);
  if (LCode < CFirstHanzi) or (LCode > CLastHanzi) then
    Exit(nil);
  EnsurePinyinReady;
  LPolyIdx := GPolyMap[LCode];
  if (LPolyIdx >= 0) and (GPolyCodeCounts[LPolyIdx] > 0) then
  begin
    SetLength(Result, GPolyCodeCounts[LPolyIdx]);
    for I := 0 to GPolyCodeCounts[LPolyIdx] - 1 do
      Result[I] := string(CSyllableAnchors[GPolyCodes[LPolyIdx][I] - CSyllableCodeBase].Syllable);
    Exit;
  end;
  LSylIdx := GSyllableLUT[LCode];
  if LSylIdx = 0 then
    Exit(nil);
  SetLength(Result, 1);
  Result[0] := string(CSyllableAnchors[LSylIdx - 1].Syllable);
end;

function TryGetPinyinInitial(const AChar: Char; out AInitial: Char): Boolean;
var
  LCode, LPolyIdx: Integer;
  LSylIdx: Word;
  LSyl: ShortString;
begin
  AInitial := #0;
  LCode := Ord(AChar);
  if (LCode < CFirstHanzi) or (LCode > CLastHanzi) then
    Exit(False);
  EnsurePinyinReady;
  LPolyIdx := GPolyMap[LCode];
  if LPolyIdx >= 0 then
  begin
    LSyl := CPolyphones[LPolyIdx].Syllables;
    if Length(LSyl) > 0 then
    begin
      AInitial := Char(LSyl[1]);
      Exit(True);
    end;
  end;
  LSylIdx := GSyllableLUT[LCode];
  if LSylIdx = 0 then
    Exit(False);
  LSyl := CSyllableAnchors[LSylIdx - 1].Syllable;
  if Length(LSyl) = 0 then
    Exit(False);
  AInitial := Char(LSyl[1]);
  Result := True;
end;

function GetPinyinInitials(const AText: string): string;
var
  LBuf: array of Char;
  LCount, I: Integer;
  LCh, LInit: Char;
begin
  if AText = '' then
    Exit('');
  SetLength(LBuf, Length(AText));
  LCount := 0;
  for I := 1 to Length(AText) do
  begin
    LCh := AText[I];
    if CharInSet(LCh, ['0'..'9', 'a'..'z']) then
    begin
      LBuf[LCount] := LCh;
      Inc(LCount);
    end
    else if CharInSet(LCh, ['A'..'Z']) then
    begin
      LBuf[LCount] := Char(Ord(LCh) + 32);
      Inc(LCount);
    end
    else if TryGetPinyinInitial(LCh, LInit) then
    begin
      LBuf[LCount] := LInit;
      Inc(LCount);
    end;
  end;
  if LCount > 0 then
    SetString(Result, PChar(@LBuf[0]), LCount)
  else
    Result := '';
end;

function CompilePinyinText(const AText: string): TDbPinyinCompiled;
var
  LLen, I, LInitCount, LTokCount: Integer;
  LCh, LPrevCh, LInit: Char;
  LInitBuf: array of Char;
  LInitMap: TArray<Integer>;
  LTokens: TArray<TDbPinyinToken>;
  LSyls: TArray<string>;
  LAfterSep, LIsWordStart, LPrevWasAscii, LPrevWasLower: Boolean;
begin
  Result := Default(TDbPinyinCompiled);
  LLen := Length(AText);
  if LLen = 0 then
    Exit;
  SetLength(LInitBuf, LLen);
  SetLength(LInitMap, LLen);
  SetLength(LTokens, LLen);
  LInitCount := 0;
  LTokCount := 0;
  LAfterSep := True;
  LPrevCh := #0;
  LPrevWasAscii := False;
  LPrevWasLower := False;

  for I := 1 to LLen do
  begin
    LCh := AText[I];
    if IsAsciiWordChar(LCh) then
    begin
      LIsWordStart := LAfterSep or (not LPrevWasAscii) or
        (CharInSet(LCh, ['A'..'Z']) and LPrevWasLower);
      if CharInSet(LCh, ['A'..'Z']) then
        LInit := Char(Ord(LCh) + 32)
      else
        LInit := LCh;
      LInitBuf[LInitCount] := LInit;
      LInitMap[LInitCount] := I;
      Inc(LInitCount);
      LTokens[LTokCount].SourceStart := I;
      LTokens[LTokCount].SourceLen := 1;
      LTokens[LTokCount].IsHanzi := False;
      LTokens[LTokCount].IsWordStart := LIsWordStart;
      SetLength(LTokens[LTokCount].Readings, 1);
      LTokens[LTokCount].Readings[0] := LInit;
      Inc(LTokCount);
      LAfterSep := False;
      LPrevWasAscii := True;
      LPrevWasLower := CharInSet(LCh, ['a'..'z', '0'..'9']);
      LPrevCh := LCh;
    end
    else if IsHanChar(LCh) then
    begin
      LSyls := GetPinyinSyllables(LCh);
      if Length(LSyls) > 0 then
      begin
        LIsWordStart := LAfterSep or LPrevWasAscii or (LPrevCh = #0);
        LInitBuf[LInitCount] := LSyls[0][1];
        LInitMap[LInitCount] := I;
        Inc(LInitCount);
        LTokens[LTokCount].SourceStart := I;
        LTokens[LTokCount].SourceLen := 1;
        LTokens[LTokCount].IsHanzi := True;
        LTokens[LTokCount].IsWordStart := LIsWordStart;
        LTokens[LTokCount].Readings := LSyls;
        Inc(LTokCount);
        Result.HasHanzi := True;
      end;
      LAfterSep := False;
      LPrevWasAscii := False;
      LPrevWasLower := False;
      LPrevCh := LCh;
    end
    else
    begin
      LAfterSep := True;
      LPrevWasAscii := False;
      LPrevWasLower := False;
      LPrevCh := LCh;
    end;
  end;

  if LInitCount > 0 then
  begin
    SetString(Result.InitialsLower, PChar(@LInitBuf[0]), LInitCount);
    SetLength(LInitMap, LInitCount);
    Result.InitialsMap := LInitMap;
  end;
  if LTokCount > 0 then
  begin
    SetLength(LTokens, LTokCount);
    Result.Tokens := LTokens;
  end;
end;

function MatchPinyinTokensScratch(const ALowerQuery: string;
  const ACompiled: TDbPinyinCompiled; var Scratch: TDbPinyinScratch;
  out AMatchKind: TDbPinyinMatchKind): Boolean;
var
  LQLen, LTokCount, LStartTok, LStride, LVisBytes: Integer;
  LBestKind: TDbPinyinMatchKind;

  procedure RecordCandidate(AStart, AEndTok, ADepth: Integer;
    AUsedFull, APartialTail: Boolean);
  var
    LKind: TDbPinyinMatchKind;
    I: Integer;
  begin
    LKind := ClassifyMatch(AStart, AEndTok, LTokCount,
      ACompiled.Tokens[AStart].IsWordStart, AUsedFull, APartialTail);
    if (LKind = pmkNone) or (KindRank(LKind) <= KindRank(LBestKind)) then
      Exit;
    LBestKind := LKind;
    Scratch.BestCount := ADepth;
    for I := 0 to ADepth - 1 do
      Scratch.BestToks[I] := Scratch.MatchedToks[I];
  end;

  procedure TryMatchFrom(ATokIdx, AQIdx, ADepth: Integer;
    AUsedFull, AHasHanzi: Boolean);
  var
    LStateIdx, R: Integer;
    LReading: string;
    LNextHasHanzi: Boolean;
  begin
    if (ATokIdx >= LTokCount) or (AQIdx > LQLen) then
      Exit;
    LStateIdx := (ATokIdx * LStride + (AQIdx - 1)) * 4 +
      (Ord(AUsedFull) shl 1) + Ord(AHasHanzi);
    if Scratch.Visited[LStateIdx] <> 0 then
      Exit;
    Scratch.Visited[LStateIdx] := 1;
    LNextHasHanzi := AHasHanzi or ACompiled.Tokens[ATokIdx].IsHanzi;
    Scratch.MatchedToks[ADepth] := ATokIdx;
    for R := 0 to High(ACompiled.Tokens[ATokIdx].Readings) do
    begin
      LReading := ACompiled.Tokens[ATokIdx].Readings[R];
      if LReading = '' then
        Continue;
      if (Length(LReading) > 1) and ReadingMatchesAtStr(LReading, ALowerQuery, AQIdx, LQLen) then
      begin
        if AQIdx + Length(LReading) - 1 = LQLen then
        begin
          if LNextHasHanzi then
            RecordCandidate(LStartTok, ATokIdx, ADepth + 1, True, False);
        end
        else
          TryMatchFrom(ATokIdx + 1, AQIdx + Length(LReading), ADepth + 1, True, LNextHasHanzi);
      end;
      if (Length(LReading) > 1) and PartialReadingMatchesEndStr(LReading, ALowerQuery, AQIdx, LQLen) and LNextHasHanzi then
        RecordCandidate(LStartTok, ATokIdx, ADepth + 1, True, True);
      if ALowerQuery[AQIdx] = LReading[1] then
      begin
        if AQIdx = LQLen then
        begin
          if LNextHasHanzi then
            RecordCandidate(LStartTok, ATokIdx, ADepth + 1, AUsedFull, False);
        end
        else
          TryMatchFrom(ATokIdx + 1, AQIdx + 1, ADepth + 1, AUsedFull, LNextHasHanzi);
      end;
    end;
  end;

begin
  AMatchKind := pmkNone;
  Scratch.BestCount := 0;
  if not ACompiled.HasHanzi then
    Exit(False);
  LQLen := Length(ALowerQuery);
  LTokCount := Length(ACompiled.Tokens);
  if (LQLen = 0) or (LTokCount = 0) or (not IsValidQuery(ALowerQuery)) then
    Exit(False);

  Scratch.EnsureCapacity(LTokCount, LQLen);
  LStride := LQLen;
  LVisBytes := LTokCount * LStride * 4;
  LBestKind := pmkNone;
  for LStartTok := 0 to LTokCount - 1 do
  begin
    if (LStartTok > 0) and (LQLen < 2) then
      Continue;
    if KindRank(LBestKind) >= KindRank(pmkFullExact) then
      Break;
    FillChar(Scratch.Visited[0], LVisBytes, 0);
    TryMatchFrom(LStartTok, 1, 0, False, False);
  end;
  if LBestKind = pmkNone then
    Exit(False);
  AMatchKind := LBestKind;
  Result := True;
end;

function MatchPinyinTokens(const ALowerQuery: string;
  const ACompiled: TDbPinyinCompiled; out AMatchKind: TDbPinyinMatchKind;
  out AMatchIndices: TArray<Integer>): Boolean;
var
  LScratch: TDbPinyinScratch;
  I: Integer;
begin
  LScratch := Default(TDbPinyinScratch);
  AMatchIndices := nil;
  Result := MatchPinyinTokensScratch(ALowerQuery, ACompiled, LScratch, AMatchKind);
  if Result and (LScratch.BestCount > 0) then
  begin
    SetLength(AMatchIndices, LScratch.BestCount);
    for I := 0 to LScratch.BestCount - 1 do
      AMatchIndices[I] := ACompiled.Tokens[LScratch.BestToks[I]].SourceStart;
  end;
end;

{ TDbPinyinNamePool }

constructor TDbPinyinNamePool.Create;
begin
  inherited Create;
  FEntryMap := TDictionary<UInt32, Integer>.Create;
end;

destructor TDbPinyinNamePool.Destroy;
begin
  FEntryMap.Free;
  inherited Destroy;
end;

procedure TDbPinyinNamePool.Clear;
begin
  FEntryMap.Clear;
  FEntries := nil;
  FTokens := nil;
  FReadings := nil;
  FInitials := nil;
  FEntryCount := 0;
  FTokenCount := 0;
  FReadingCount := 0;
  FInitialCount := 0;
end;

procedure TDbPinyinNamePool.TrimExcess;
begin
  SetLength(FEntries, FEntryCount);
  SetLength(FTokens, FTokenCount);
  SetLength(FReadings, FReadingCount);
  SetLength(FInitials, FInitialCount);
end;

function TDbPinyinNamePool.AddEntrySlot: Integer;
var
  NewCap: Integer;
begin
  if FEntryCount >= Length(FEntries) then
  begin
    NewCap := Max(64, Length(FEntries) * 2);
    SetLength(FEntries, NewCap);
  end;
  Result := FEntryCount;
  Inc(FEntryCount);
end;

function TDbPinyinNamePool.AddTokenSlot: Integer;
var
  NewCap: Integer;
begin
  if FTokenCount >= Length(FTokens) then
  begin
    NewCap := Max(256, Length(FTokens) * 2);
    SetLength(FTokens, NewCap);
  end;
  Result := FTokenCount;
  Inc(FTokenCount);
end;

function TDbPinyinNamePool.AddReading(Code: Word): UInt32;
var
  NewCap: Integer;
begin
  if FReadingCount >= Length(FReadings) then
  begin
    NewCap := Max(256, Length(FReadings) * 2);
    SetLength(FReadings, NewCap);
  end;
  Result := UInt32(FReadingCount);
  FReadings[FReadingCount] := Code;
  Inc(FReadingCount);
end;

function TDbPinyinNamePool.AddInitial(Ch: Byte): UInt32;
var
  NewCap: Integer;
begin
  if FInitialCount >= Length(FInitials) then
  begin
    NewCap := Max(256, Length(FInitials) * 2);
    SetLength(FInitials, NewCap);
  end;
  Result := UInt32(FInitialCount);
  FInitials[FInitialCount] := Ch;
  Inc(FInitialCount);
end;

function TDbPinyinNamePool.AddName(NameId: UInt32; const Name: string): Boolean;
var
  I, J, LLen, LEntryIdx, LTokIdx, LCode, LPolyIdx: Integer;
  LCh, LPrevCh: Char;
  LAfterSep, LPrevWasAscii, LPrevWasLower, LIsWordStart: Boolean;
  LInitStart, LTokStart, LReadOff: UInt32;
  LSylIdx: Word;
  LByte: Byte;
begin
  if FEntryMap.ContainsKey(NameId) then
    Exit(True);
  // CJK-only pool: skip pure ASCII / non-Hanzi names to preserve RSS budget.
  if not ContainsHanzi(Name) then
    Exit(False);
  EnsurePinyinReady;
  LLen := Length(Name);
  if LLen > High(UInt16) then
    LLen := High(UInt16);

  LInitStart := UInt32(FInitialCount);
  LTokStart := UInt32(FTokenCount);
  LAfterSep := True;
  LPrevWasAscii := False;
  LPrevWasLower := False;
  LPrevCh := #0;

  for I := 1 to LLen do
  begin
    LCh := Name[I];
    if IsAsciiWordChar(LCh) then
    begin
      LIsWordStart := LAfterSep or (not LPrevWasAscii) or
        (CharInSet(LCh, ['A'..'Z']) and LPrevWasLower);
      if CharInSet(LCh, ['A'..'Z']) then
        LByte := Byte(Ord(LCh) + 32)
      else
        LByte := Byte(Ord(LCh));
      AddInitial(LByte);
      LReadOff := AddReading(Word(LByte));
      LTokIdx := AddTokenSlot;
      FTokens[LTokIdx].SourceStart := Word(I);
      FTokens[LTokIdx].Flags := Ord(LIsWordStart) * CTokFlagWordStart;
      FTokens[LTokIdx].ReadingCount := 1;
      FTokens[LTokIdx].ReadingOffset := LReadOff;
      LAfterSep := False;
      LPrevWasAscii := True;
      LPrevWasLower := CharInSet(LCh, ['a'..'z', '0'..'9']);
      LPrevCh := LCh;
    end
    else if IsHanChar(LCh) then
    begin
      LCode := Ord(LCh);
      LPolyIdx := GPolyMap[LCode];
      LReadOff := UInt32(FReadingCount);
      if (LPolyIdx >= 0) and (GPolyCodeCounts[LPolyIdx] > 0) then
      begin
        LIsWordStart := LAfterSep or LPrevWasAscii or (LPrevCh = #0);
        for J := 0 to GPolyCodeCounts[LPolyIdx] - 1 do
          AddReading(GPolyCodes[LPolyIdx][J]);
        AddInitial(Byte(Ord(CSyllableAnchors[GPolyCodes[LPolyIdx][0] - CSyllableCodeBase].Syllable[1])));
        LTokIdx := AddTokenSlot;
        FTokens[LTokIdx].SourceStart := Word(I);
        FTokens[LTokIdx].Flags := CTokFlagHanzi or (Ord(LIsWordStart) * CTokFlagWordStart);
        FTokens[LTokIdx].ReadingCount := GPolyCodeCounts[LPolyIdx];
        FTokens[LTokIdx].ReadingOffset := LReadOff;
      end
      else
      begin
        LSylIdx := GSyllableLUT[LCode];
        if LSylIdx > 0 then
        begin
          LIsWordStart := LAfterSep or LPrevWasAscii or (LPrevCh = #0);
          AddReading(Word(CSyllableCodeBase + LSylIdx - 1));
          AddInitial(Byte(Ord(CSyllableAnchors[LSylIdx - 1].Syllable[1])));
          LTokIdx := AddTokenSlot;
          FTokens[LTokIdx].SourceStart := Word(I);
          FTokens[LTokIdx].Flags := CTokFlagHanzi or (Ord(LIsWordStart) * CTokFlagWordStart);
          FTokens[LTokIdx].ReadingCount := 1;
          FTokens[LTokIdx].ReadingOffset := LReadOff;
        end;
      end;
      LAfterSep := False;
      LPrevWasAscii := False;
      LPrevWasLower := False;
      LPrevCh := LCh;
    end
    else
    begin
      LAfterSep := True;
      LPrevWasAscii := False;
      LPrevWasLower := False;
      LPrevCh := LCh;
    end;
  end;

  if UInt32(FTokenCount) = LTokStart then
    Exit(False);
  LEntryIdx := AddEntrySlot;
  FEntries[LEntryIdx].TokenOffset := LTokStart;
  FEntries[LEntryIdx].TokenCount := Word(UInt32(FTokenCount) - LTokStart);
  FEntries[LEntryIdx].InitOffset := LInitStart;
  FEntries[LEntryIdx].InitLen := Word(UInt32(FInitialCount) - LInitStart);
  FEntryMap.Add(NameId, LEntryIdx);
  Result := True;
end;

function TDbPinyinNamePool.HasEntry(NameId: UInt32): Boolean;
begin
  Result := FEntryMap.ContainsKey(NameId);
end;

function TDbPinyinNamePool.TryGetEntryRaw(NameId: UInt32;
  out Entry: TDbPinyinNamePoolEntry): Boolean;
var
  Idx: Integer;
begin
  Entry := System.Default(TDbPinyinNamePoolEntry);
  if FEntryMap.TryGetValue(NameId, Idx) then
  begin
    Entry := FEntries[Idx];
    Exit(True);
  end;
  Result := False;
end;

function TDbPinyinNamePool.GetTokensPtr: PDbPinyinPoolToken;
begin
  if Length(FTokens) > 0 then
    Result := @FTokens[0]
  else
    Result := nil;
end;

function TDbPinyinNamePool.GetReadingsPtr: System.PWord;
begin
  if Length(FReadings) > 0 then
    Result := @FReadings[0]
  else
    Result := nil;
end;

function TDbPinyinNamePool.GetInitialsPtr: PByte;
begin
  if Length(FInitials) > 0 then
    Result := @FInitials[0]
  else
    Result := nil;
end;

function TDbPinyinNamePool.InitialsMatchPrefix(NameId: UInt32;
  const LowerQuery: string): Boolean;
var
  LEntryIdx, I, LQLen: Integer;
  LInitOff: UInt32;
begin
  LQLen := Length(LowerQuery);
  if (LQLen = 0) or (not FEntryMap.TryGetValue(NameId, LEntryIdx)) then
    Exit(False);
  if FEntries[LEntryIdx].InitLen < LQLen then
    Exit(False);
  LInitOff := FEntries[LEntryIdx].InitOffset;
  for I := 0 to LQLen - 1 do
    if FInitials[LInitOff + UInt32(I)] <> Byte(Ord(LowerQuery[I + 1])) then
      Exit(False);
  Result := True;
end;

function TDbPinyinNamePool.MatchNameId(NameId: UInt32;
  const LowerQuery: string; var Scratch: TDbPinyinScratch;
  out MatchKind: TDbPinyinMatchKind): Boolean;
var
  LEntryIdx, LTokBase, LTokCount, LQLen, LStartTok, LStride, LVisBytes: Integer;
  LBestKind: TDbPinyinMatchKind;

  procedure RecordCand(AStart, AEndTok, ADepth: Integer;
    AUsedFull, APartialTail: Boolean);
  var
    LKind: TDbPinyinMatchKind;
    I: Integer;
  begin
    LKind := ClassifyMatch(AStart, AEndTok, LTokCount,
      (FTokens[LTokBase + AStart].Flags and CTokFlagWordStart) <> 0,
      AUsedFull, APartialTail);
    if (LKind = pmkNone) or (KindRank(LKind) <= KindRank(LBestKind)) then
      Exit;
    LBestKind := LKind;
    Scratch.BestCount := ADepth;
    for I := 0 to ADepth - 1 do
      Scratch.BestToks[I] := Scratch.MatchedToks[I];
  end;

  procedure TryMatchPool(ATokIdx, AQIdx, ADepth: Integer;
    AUsedFull, AHasHanzi: Boolean);
  var
    LStateIdx, R, LReadOff: Integer;
    LTok: TDbPinyinPoolToken;
    LCode: Word;
    LNextHasHanzi: Boolean;
    LSyl: ShortString;
    LChByte: Byte;
  begin
    if (ATokIdx >= LTokCount) or (AQIdx > LQLen) then
      Exit;
    LStateIdx := (ATokIdx * LStride + (AQIdx - 1)) * 4 +
      (Ord(AUsedFull) shl 1) + Ord(AHasHanzi);
    if Scratch.Visited[LStateIdx] <> 0 then
      Exit;
    Scratch.Visited[LStateIdx] := 1;
    LTok := FTokens[LTokBase + ATokIdx];
    LNextHasHanzi := AHasHanzi or ((LTok.Flags and CTokFlagHanzi) <> 0);
    Scratch.MatchedToks[ADepth] := ATokIdx;
    LReadOff := Integer(LTok.ReadingOffset);
    for R := 0 to Integer(LTok.ReadingCount) - 1 do
    begin
      LCode := FReadings[LReadOff + R];
      if LCode >= CSyllableCodeBase then
      begin
        LSyl := CSyllableAnchors[LCode - CSyllableCodeBase].Syllable;
        if (Length(LSyl) > 1) and ReadingMatchesAtShort(LSyl, LowerQuery, AQIdx, LQLen) then
        begin
          if AQIdx + Length(LSyl) - 1 = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, True, False);
          end
          else
            TryMatchPool(ATokIdx + 1, AQIdx + Length(LSyl), ADepth + 1, True, LNextHasHanzi);
        end;
        if (Length(LSyl) > 1) and PartialReadingMatchesEndShort(LSyl, LowerQuery, AQIdx, LQLen) and LNextHasHanzi then
          RecordCand(LStartTok, ATokIdx, ADepth + 1, True, True);
        if Ord(LowerQuery[AQIdx]) = Ord(LSyl[1]) then
        begin
          if AQIdx = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, AUsedFull, False);
          end
          else
            TryMatchPool(ATokIdx + 1, AQIdx + 1, ADepth + 1, AUsedFull, LNextHasHanzi);
        end;
      end
      else
      begin
        LChByte := Byte(LCode);
        if Ord(LowerQuery[AQIdx]) = LChByte then
        begin
          if AQIdx = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, AUsedFull, False);
          end
          else
            TryMatchPool(ATokIdx + 1, AQIdx + 1, ADepth + 1, AUsedFull, LNextHasHanzi);
        end;
      end;
    end;
  end;

begin
  MatchKind := pmkNone;
  Scratch.BestCount := 0;
  LQLen := Length(LowerQuery);
  if (LQLen = 0) or (not IsValidQuery(LowerQuery)) or
     (not FEntryMap.TryGetValue(NameId, LEntryIdx)) then
    Exit(False);
  LTokBase := Integer(FEntries[LEntryIdx].TokenOffset);
  LTokCount := Integer(FEntries[LEntryIdx].TokenCount);
  if LTokCount = 0 then
    Exit(False);

  Scratch.EnsureCapacity(LTokCount, LQLen);
  LStride := LQLen;
  LVisBytes := LTokCount * LStride * 4;
  LBestKind := pmkNone;
  for LStartTok := 0 to LTokCount - 1 do
  begin
    if (LStartTok > 0) and (LQLen < 2) then
      Continue;
    if KindRank(LBestKind) >= KindRank(pmkFullExact) then
      Break;
    FillChar(Scratch.Visited[0], LVisBytes, 0);
    TryMatchPool(LStartTok, 1, 0, False, False);
  end;
  if LBestKind = pmkNone then
    Exit(False);
  MatchKind := LBestKind;
  Result := True;
end;

{ TDbPinyinMappedView }

procedure TDbPinyinMappedView.Clear;
begin
  NameIds := nil;
  Entries := nil;
  Tokens := nil;
  Readings := nil;
  Initials := nil;
  EntryCount := 0;
  TokenCount := 0;
  ReadingCount := 0;
  InitialCount := 0;
end;

function TDbPinyinMappedView.IsEmpty: Boolean;
begin
  Result := (EntryCount = 0) or (NameIds = nil) or (Entries = nil);
end;

function TDbPinyinMappedView.FindEntryIndex(NameId: UInt32): Integer;
var
  Lo, Hi, Mid: Int64;
  V: UInt32;
begin
  if (EntryCount = 0) or (NameIds = nil) then
    Exit(-1);
  Lo := 0;
  Hi := Int64(EntryCount) - 1;
  while Lo <= Hi do
  begin
    Mid := Lo + ((Hi - Lo) shr 1);
    V := PUInt32(PByte(NameIds) + NativeUInt(Mid) * SizeOf(UInt32))^;
    if V = NameId then
      Exit(Integer(Mid))
    else if V < NameId then
      Lo := Mid + 1
    else
      Hi := Mid - 1;
  end;
  Result := -1;
end;

function TDbPinyinMappedView.TryFindSequential(NameId: UInt32;
  var Cursor: UInt32; out EntryIdx: Integer): Boolean;
var
  V: UInt32;
begin
  EntryIdx := -1;
  if (EntryCount = 0) or (NameIds = nil) then
    Exit(False);
  while Cursor < EntryCount do
  begin
    V := PUInt32(PByte(NameIds) + NativeUInt(Cursor) * SizeOf(UInt32))^;
    if V < NameId then
      Inc(Cursor)
    else if V = NameId then
    begin
      EntryIdx := Integer(Cursor);
      Inc(Cursor);
      Exit(True);
    end
    else
      Exit(False);
  end;
  Result := False;
end;

function TDbPinyinMappedView.HasEntry(NameId: UInt32): Boolean;
begin
  Result := FindEntryIndex(NameId) >= 0;
end;

function TDbPinyinMappedView.InitialsMatchPrefix(NameId: UInt32;
  const LowerQuery: string): Boolean;
var
  LEntryIdx, I, LQLen: Integer;
  LEntry: TDbPinyinNamePoolEntry;
  LInitPtr: PByte;
begin
  LQLen := Length(LowerQuery);
  if (LQLen = 0) or (Initials = nil) then
    Exit(False);
  LEntryIdx := FindEntryIndex(NameId);
  if LEntryIdx < 0 then
    Exit(False);
  LEntry := PDbPinyinNamePoolEntry(PByte(Entries) + NativeUInt(LEntryIdx) * SizeOf(TDbPinyinNamePoolEntry))^;
  if (LEntry.InitLen < LQLen) or (UInt64(LEntry.InitOffset) + UInt64(LQLen) > UInt64(InitialCount)) then
    Exit(False);
  LInitPtr := PByte(Initials) + NativeUInt(LEntry.InitOffset);
  for I := 0 to LQLen - 1 do
    if LInitPtr[I] <> Byte(Ord(LowerQuery[I + 1])) then
      Exit(False);
  Result := True;
end;

function TDbPinyinMappedView.MatchEntryIndex(EntryIdx: Integer;
  const LowerQuery: string; var Scratch: TDbPinyinScratch;
  out MatchKind: TDbPinyinMatchKind): Boolean;
var
  LEntry: TDbPinyinNamePoolEntry;
  LTokBase, LTokCount, LQLen, LStartTok, LStride, LVisBytes: Integer;
  LBestKind: TDbPinyinMatchKind;
  LToksBase: PDbPinyinPoolToken;
  LReadsBase: System.PWord;
  LReadTotal: UInt32;

  function GetTok(Idx: Integer): TDbPinyinPoolToken;
  begin
    Result := PDbPinyinPoolToken(PByte(LToksBase) + NativeUInt(Idx) * SizeOf(TDbPinyinPoolToken))^;
  end;

  function GetRead(Idx: UInt32): Word;
  begin
    Result := System.PWord(PByte(LReadsBase) + NativeUInt(Idx) * SizeOf(Word))^;
  end;

  procedure RecordCand(AStart, AEndTok, ADepth: Integer;
    AUsedFull, APartialTail: Boolean);
  var
    LKind: TDbPinyinMatchKind;
    I: Integer;
  begin
    LKind := ClassifyMatch(AStart, AEndTok, LTokCount,
      (GetTok(LTokBase + AStart).Flags and CTokFlagWordStart) <> 0,
      AUsedFull, APartialTail);
    if (LKind = pmkNone) or (KindRank(LKind) <= KindRank(LBestKind)) then
      Exit;
    LBestKind := LKind;
    Scratch.BestCount := ADepth;
    for I := 0 to ADepth - 1 do
      Scratch.BestToks[I] := Scratch.MatchedToks[I];
  end;

  procedure TryMatchMapped(ATokIdx, AQIdx, ADepth: Integer;
    AUsedFull, AHasHanzi: Boolean);
  var
    LStateIdx, R: Integer;
    LReadOff: UInt32;
    LTok: TDbPinyinPoolToken;
    LCode: Word;
    LNextHasHanzi: Boolean;
    LSyl: ShortString;
    LChByte: Byte;
  begin
    if (ATokIdx >= LTokCount) or (AQIdx > LQLen) then
      Exit;
    LStateIdx := (ATokIdx * LStride + (AQIdx - 1)) * 4 +
      (Ord(AUsedFull) shl 1) + Ord(AHasHanzi);
    if Scratch.Visited[LStateIdx] <> 0 then
      Exit;
    Scratch.Visited[LStateIdx] := 1;
    LTok := GetTok(LTokBase + ATokIdx);
    LNextHasHanzi := AHasHanzi or ((LTok.Flags and CTokFlagHanzi) <> 0);
    Scratch.MatchedToks[ADepth] := ATokIdx;
    LReadOff := LTok.ReadingOffset;
    if UInt64(LReadOff) + UInt64(LTok.ReadingCount) > UInt64(LReadTotal) then
      Exit;
    for R := 0 to Integer(LTok.ReadingCount) - 1 do
    begin
      LCode := GetRead(LReadOff + UInt32(R));
      if LCode >= CSyllableCodeBase then
      begin
        if (LCode - CSyllableCodeBase) > High(CSyllableAnchors) then
          Continue;
        LSyl := CSyllableAnchors[LCode - CSyllableCodeBase].Syllable;
        if (Length(LSyl) > 1) and ReadingMatchesAtShort(LSyl, LowerQuery, AQIdx, LQLen) then
        begin
          if AQIdx + Length(LSyl) - 1 = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, True, False);
          end
          else
            TryMatchMapped(ATokIdx + 1, AQIdx + Length(LSyl), ADepth + 1, True, LNextHasHanzi);
        end;
        if (Length(LSyl) > 1) and PartialReadingMatchesEndShort(LSyl, LowerQuery, AQIdx, LQLen) and LNextHasHanzi then
          RecordCand(LStartTok, ATokIdx, ADepth + 1, True, True);
        if Ord(LowerQuery[AQIdx]) = Ord(LSyl[1]) then
        begin
          if AQIdx = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, AUsedFull, False);
          end
          else
            TryMatchMapped(ATokIdx + 1, AQIdx + 1, ADepth + 1, AUsedFull, LNextHasHanzi);
        end;
      end
      else
      begin
        LChByte := Byte(LCode);
        if Ord(LowerQuery[AQIdx]) = LChByte then
        begin
          if AQIdx = LQLen then
          begin
            if LNextHasHanzi then
              RecordCand(LStartTok, ATokIdx, ADepth + 1, AUsedFull, False);
          end
          else
            TryMatchMapped(ATokIdx + 1, AQIdx + 1, ADepth + 1, AUsedFull, LNextHasHanzi);
        end;
      end;
    end;
  end;

begin
  MatchKind := pmkNone;
  Scratch.BestCount := 0;
  LQLen := Length(LowerQuery);
  if (LQLen = 0) or (not IsValidQuery(LowerQuery)) or
     (EntryIdx < 0) or (UInt32(EntryIdx) >= EntryCount) or
     (Entries = nil) or (Tokens = nil) or (Readings = nil) then
    Exit(False);
  LEntry := PDbPinyinNamePoolEntry(PByte(Entries) + NativeUInt(EntryIdx) * SizeOf(TDbPinyinNamePoolEntry))^;
  LTokBase := Integer(LEntry.TokenOffset);
  LTokCount := Integer(LEntry.TokenCount);
  if (LTokCount = 0) or (UInt64(LEntry.TokenOffset) + UInt64(LEntry.TokenCount) > UInt64(TokenCount)) then
    Exit(False);

  LToksBase := Tokens;
  LReadsBase := Readings;
  LReadTotal := ReadingCount;
  Scratch.EnsureCapacity(LTokCount, LQLen);
  LStride := LQLen;
  LVisBytes := LTokCount * LStride * 4;
  LBestKind := pmkNone;
  for LStartTok := 0 to LTokCount - 1 do
  begin
    if (LStartTok > 0) and (LQLen < 2) then
      Continue;
    if KindRank(LBestKind) >= KindRank(pmkFullExact) then
      Break;
    FillChar(Scratch.Visited[0], LVisBytes, 0);
    TryMatchMapped(LStartTok, 1, 0, False, False);
  end;
  if LBestKind = pmkNone then
    Exit(False);
  MatchKind := LBestKind;
  Result := True;
end;

function TDbPinyinMappedView.MatchNameId(NameId: UInt32;
  const LowerQuery: string; var Scratch: TDbPinyinScratch;
  out MatchKind: TDbPinyinMatchKind): Boolean;
var
  Idx: Integer;
begin
  MatchKind := pmkNone;
  Idx := FindEntryIndex(NameId);
  if Idx < 0 then
    Exit(False);
  Result := MatchEntryIndex(Idx, LowerQuery, Scratch, MatchKind);
end;

initialization
  GLutLock := TObject.Create;

finalization
  FreeAndNil(GLutLock);

end.
