{ ============================================================================
  DeepBase.HB.UiLocale - Built-in 16-Language Lookup Table for HB UI Chrome

  Extracted from DeepBase.EHAI.Types to keep Core units <= 1200 lines.
  Pure RTL, zero VCL/FMX dependency.
  ============================================================================ }

unit DeepBase.HB.UiLocale;

interface

function LookupHbUiBuiltin(const ALang, AKey, ADefaultZh: string): string;

implementation

function LookupHbUiBuiltin(const ALang, AKey, ADefaultZh: string): string;
begin
  if AKey = 'hb.choice.rec' then
  begin
    if ALang = 'zh-TW' then Exit('推薦');
    if ALang = 'ja-JP' then Exit('推奨');
    if ALang = 'ko-KR' then Exit('추천');
    if ALang = 'de-DE' then Exit('Empf.');
    if ALang = 'fr-FR' then Exit('Rec.');
    if ALang = 'es-ES' then Exit('Rec.');
    if ALang = 'it-IT' then Exit('Cons.');
    if ALang = 'pt-BR' then Exit('Rec.');
    if ALang = 'ru-RU' then Exit('Рек.');
    if ALang = 'nl-NL' then Exit('Aanb.');
    if ALang = 'pl-PL' then Exit('Polec.');
    if ALang = 'ar-SA' then Exit('موصى');
    if ALang = 'th-TH' then Exit('แนะนำ');
    if ALang = 'vi-VN' then Exit('Đề xuất');
    Exit('Rec.');
  end;
  if AKey = 'hb.choice.consequence' then
  begin
    if ALang = 'zh-TW' then Exit('結果');
    if ALang = 'ja-JP' then Exit('結果');
    if ALang = 'ko-KR' then Exit('결과');
    if ALang = 'de-DE' then Exit('Folge');
    if ALang = 'fr-FR' then Exit('Effet');
    if ALang = 'es-ES' then Exit('Efecto');
    if ALang = 'it-IT' then Exit('Effetto');
    if ALang = 'pt-BR' then Exit('Efeito');
    if ALang = 'ru-RU' then Exit('Итог');
    if ALang = 'nl-NL' then Exit('Gevolg');
    if ALang = 'pl-PL' then Exit('Skutek');
    if ALang = 'ar-SA' then Exit('النتيجة');
    if ALang = 'th-TH' then Exit('ผลลัพธ์');
    if ALang = 'vi-VN' then Exit('Kết quả');
    Exit('Effect');
  end;
  if AKey = 'hb.choice.key8' then
  begin
    if ALang = 'zh-TW' then Exit('換一批');
    if ALang = 'ja-JP' then Exit('別の候補');
    if ALang = 'ko-KR' then Exit('다시 추천');
    if ALang = 'de-DE' then Exit('Neu laden');
    if ALang = 'fr-FR' then Exit('Autres');
    if ALang = 'es-ES' then Exit('Cambiar');
    if ALang = 'it-IT' then Exit('Altre');
    if ALang = 'pt-BR' then Exit('Outras');
    if ALang = 'ru-RU' then Exit('Другие');
    if ALang = 'nl-NL' then Exit('Andere');
    if ALang = 'pl-PL' then Exit('Inne');
    if ALang = 'ar-SA' then Exit('تبديل');
    if ALang = 'th-TH' then Exit('ชุดอื่น');
    if ALang = 'vi-VN' then Exit('Đổi gợi ý');
    Exit('Regenerate');
  end;
  if AKey = 'hb.choice.key8_desc' then
  begin
    if ALang = 'zh-TW' then Exit('在目前情境換一組候選');
    if ALang = 'ja-JP' then Exit('現在の条件で別の候補を表示');
    if ALang = 'ko-KR' then Exit('현재 상황에서 다른 후보 보기');
    if ALang = 'de-DE' then Exit('Andere Vorschläge für diesen Kontext');
    if ALang = 'fr-FR' then Exit('Autres propositions pour ce contexte');
    if ALang = 'es-ES' then Exit('Generar otras opciones aquí');
    if ALang = 'it-IT' then Exit('Mostra altre opzioni nel contesto');
    if ALang = 'pt-BR' then Exit('Gerar outras opções neste contexto');
    if ALang = 'ru-RU' then Exit('Показать другие варианты');
    if ALang = 'nl-NL' then Exit('Toon andere voorstellen');
    if ALang = 'pl-PL' then Exit('Pokaż inne propozycje');
    if ALang = 'ar-SA' then Exit('عرض خيارات أخرى في هذا السياق');
    if ALang = 'th-TH' then Exit('แสดงตัวเลือกชุดอื่นในบริบทนี้');
    if ALang = 'vi-VN' then Exit('Tạo bộ gợi ý khác cho ngữ cảnh này');
    Exit('Show a different set of options');
  end;
  if AKey = 'hb.choice.key9' then
  begin
    if ALang = 'zh-TW' then Exit('自行輸入');
    if ALang = 'ja-JP' then Exit('自由入力');
    if ALang = 'ko-KR' then Exit('직접 입력');
    if ALang = 'de-DE' then Exit('Eigene Eingabe');
    if ALang = 'fr-FR' then Exit('Saisie libre');
    if ALang = 'es-ES' then Exit('Entrada propia');
    if ALang = 'it-IT' then Exit('Inserisci tu');
    if ALang = 'pt-BR' then Exit('Digitar');
    if ALang = 'ru-RU' then Exit('Свой ввод');
    if ALang = 'nl-NL' then Exit('Eigen invoer');
    if ALang = 'pl-PL' then Exit('Własny wpis');
    if ALang = 'ar-SA' then Exit('إدخال مخصص');
    if ALang = 'th-TH' then Exit('กรอกเอง');
    if ALang = 'vi-VN' then Exit('Tự nhập');
    Exit('Custom Input');
  end;
  if AKey = 'hb.choice.key9_desc' then
  begin
    if ALang = 'zh-TW' then Exit('手動輸入或跳過預設框架');
    if ALang = 'ja-JP' then Exit('手入力または定型枠を使わず作成');
    if ALang = 'ko-KR' then Exit('직접 입력하거나 기본 틀 건너뛰기');
    if ALang = 'de-DE' then Exit('Manuell eingeben oder Vorlagen überspringen');
    if ALang = 'fr-FR' then Exit('Saisir librement sans modèle imposé');
    if ALang = 'es-ES' then Exit('Escribir manualmente o saltar plantillas');
    if ALang = 'it-IT' then Exit('Inserisci manualmente o salta i modelli');
    if ALang = 'pt-BR' then Exit('Digitar manualmente ou pular modelos');
    if ALang = 'ru-RU' then Exit('Ввести вручную или обойти шаблоны');
    if ALang = 'nl-NL' then Exit('Handmatig invoeren of sjablonen overslaan');
    if ALang = 'pl-PL' then Exit('Wpisz ręcznie lub pomiń szablony');
    if ALang = 'ar-SA' then Exit('إدخال يدوي أو تجاوز القوالب الجاهزة');
    if ALang = 'th-TH' then Exit('พิมพ์เองหรือข้ามกรอบที่ตั้งไว้');
    if ALang = 'vi-VN' then Exit('Nhập thủ công hoặc bỏ qua khung mẫu');
    Exit('Type your own or bypass presets');
  end;
  if AKey = 'hb.choice.key0' then
  begin
    if ALang = 'zh-TW' then Exit('返回');
    if ALang = 'ja-JP' then Exit('戻る');
    if ALang = 'ko-KR' then Exit('뒤로');
    if ALang = 'de-DE' then Exit('Zurück');
    if ALang = 'fr-FR' then Exit('Retour');
    if ALang = 'es-ES' then Exit('Volver');
    if ALang = 'it-IT' then Exit('Indietro');
    if ALang = 'pt-BR' then Exit('Voltar');
    if ALang = 'ru-RU' then Exit('Назад');
    if ALang = 'nl-NL' then Exit('Terug');
    if ALang = 'pl-PL' then Exit('Wstecz');
    if ALang = 'ar-SA' then Exit('رجوع');
    if ALang = 'th-TH' then Exit('กลับ');
    if ALang = 'vi-VN' then Exit('Quay lại');
    Exit('Back');
  end;
  if AKey = 'hb.choice.key0_desc' then
  begin
    if ALang = 'zh-TW' then Exit('返回上一步');
    if ALang = 'ja-JP' then Exit('前の手順に戻る');
    if ALang = 'ko-KR' then Exit('이전 단계로 돌아가기');
    if ALang = 'de-DE' then Exit('Zum vorherigen Schritt');
    if ALang = 'fr-FR' then Exit('Revenir à l''étape précédente');
    if ALang = 'es-ES' then Exit('Volver al paso anterior');
    if ALang = 'it-IT' then Exit('Torna al passaggio precedente');
    if ALang = 'pt-BR' then Exit('Voltar ao passo anterior');
    if ALang = 'ru-RU' then Exit('К предыдущему шагу');
    if ALang = 'nl-NL' then Exit('Naar vorige stap');
    if ALang = 'pl-PL' then Exit('Wróć do poprzedniego kroku');
    if ALang = 'ar-SA' then Exit('العودة إلى الخطوة السابقة');
    if ALang = 'th-TH' then Exit('กลับไปขั้นตอนก่อนหน้า');
    if ALang = 'vi-VN' then Exit('Quay lại bước trước');
    Exit('Return to previous step');
  end;
  if AKey = 'hb.ics.det_default' then
  begin
    if ALang = 'zh-TW' then Exit('本機確定性預演、核對與匯出');
    if ALang = 'ja-JP' then Exit('ローカルプレビュー・照合・書き出し');
    if ALang = 'ko-KR' then Exit('로컬 미리보기·대조·내보내기');
    if ALang = 'de-DE' then Exit('Lokale Vorschau, Prüfung & Export');
    if ALang = 'fr-FR' then Exit('Aperçu local, contrôle et export');
    if ALang = 'es-ES' then Exit('Vista previa, revisión y exportación local');
    if ALang = 'it-IT' then Exit('Anteprima locale, verifica ed esportazione');
    if ALang = 'pt-BR' then Exit('Prévia local, revisão e exportação');
    if ALang = 'ru-RU' then Exit('Локальный просмотр, сверка и экспорт');
    if ALang = 'nl-NL' then Exit('Lokale voorbeeldweergave en export');
    if ALang = 'pl-PL' then Exit('Lokalny podgląd, weryfikacja i eksport');
    if ALang = 'ar-SA' then Exit('المعاينة والمطابقة والتصدير محلياً');
    if ALang = 'th-TH' then Exit('แสดงตัวอย่าง ตรวจสอบ และส่งออกในเครื่อง');
    if ALang = 'vi-VN' then Exit('Xem trước, đối chiếu và xuất cục bộ');
    Exit('local preview, check, and export');
  end;
  if AKey = 'hb.ics.ai_default' then
  begin
    if ALang = 'zh-TW' then Exit('AI 候選起草與智慧歸類');
    if ALang = 'ja-JP' then Exit('AI候補作成と自動分類');
    if ALang = 'ko-KR' then Exit('AI 초안 작성 및 분류');
    if ALang = 'de-DE' then Exit('AI-Entwürfe und Gruppierung');
    if ALang = 'fr-FR' then Exit('Brouillons et regroupements IA');
    if ALang = 'es-ES' then Exit('Borradores y agrupación con IA');
    if ALang = 'it-IT' then Exit('Bozze e raggruppamento IA');
    if ALang = 'pt-BR' then Exit('Rascunhos e agrupamento IA');
    if ALang = 'ru-RU' then Exit('Черновики и группировка ИИ');
    if ALang = 'nl-NL' then Exit('AI-concepten en groepering');
    if ALang = 'pl-PL' then Exit('Szkice i grupowanie AI');
    if ALang = 'ar-SA' then Exit('مسودات وتجميع الذكاء الاصطناعي');
    if ALang = 'th-TH' then Exit('การร่างและจัดกลุ่มด้วย AI');
    if ALang = 'vi-VN' then Exit('Bản nháp và gom nhóm AI');
    Exit('AI drafting and clustering');
  end;
  if AKey = 'hb.ics.no_key_fmt' then
  begin
    if ALang = 'zh-TW' then Exit('未設定 AI 金鑰：仍可離線使用 %s；AI 僅加速 %s');
    if ALang = 'ja-JP' then Exit('AIキー未設定：オフラインで %s が使えます（AI加速：%s）');
    if ALang = 'ko-KR' then Exit('AI 키 없음: 오프라인 %s 사용 가능 (AI 가속: %s)');
    if ALang = 'de-DE' then Exit('Kein AI-Schlüssel: Offline %s funktioniert weiter; AI beschleunigt %s');
    if ALang = 'fr-FR' then Exit('Aucune clé IA : %s hors ligne fonctionne ; l''IA accélère %s');
    if ALang = 'es-ES' then Exit('Sin clave IA: %s funciona sin conexión; la IA acelera %s');
    if ALang = 'it-IT' then Exit('Nessuna chiave IA: %s offline funziona; l''IA accelera %s');
    if ALang = 'pt-BR' then Exit('Sem chave IA: %s offline funciona; IA acelera %s');
    if ALang = 'ru-RU' then Exit('Нет ключа ИИ: офлайн %s работает; ИИ ускоряет %s');
    if ALang = 'nl-NL' then Exit('Geen AI-sleutel: offline %s werkt; AI versnelt %s');
    if ALang = 'pl-PL' then Exit('Brak klucza AI: offline %s działa; AI przyspiesza %s');
    if ALang = 'ar-SA' then Exit('لا يوجد مفتاح AI: يعمل %s دون اتصال؛ الذكاء الاصطناعي يسرّع %s');
    if ALang = 'th-TH' then Exit('ยังไม่มีคีย์ AI: ใช้งาน %s แบบออฟไลน์ได้; AI ช่วยเร่ง %s');
    if ALang = 'vi-VN' then Exit('Chưa có khóa AI: %s ngoại tuyến vẫn chạy; AI chỉ tăng tốc %s');
    Exit('No AI key configured: offline %s still works; AI only accelerates %s');
  end;
  if AKey = 'hb.ics.offline_fmt' then
  begin
    if ALang = 'zh-TW' then Exit('目前離線：僅使用本機 %s；連線後可加速 %s');
    if ALang = 'ja-JP' then Exit('オフライン中：ローカルの %s のみ使用（接続時AI加速：%s）');
    if ALang = 'ko-KR' then Exit('오프라인: 로컬 %s만 사용 (온라인 시 가속: %s)');
    if ALang = 'de-DE' then Exit('Offline: nur lokal %s; online beschleunigt AI %s');
    if ALang = 'fr-FR' then Exit('Hors ligne : %s local seul ; en ligne l''IA accélère %s');
    if ALang = 'es-ES' then Exit('Sin conexión: solo %s local; en línea IA acelera %s');
    if ALang = 'it-IT' then Exit('Offline: solo %s locale; online l''IA accelera %s');
    if ALang = 'pt-BR' then Exit('Offline: apenas %s local; online IA acelera %s');
    if ALang = 'ru-RU' then Exit('Офлайн: только локально %s; онлайн ИИ ускоряет %s');
    if ALang = 'nl-NL' then Exit('Offline: alleen lokaal %s; online versnelt AI %s');
    if ALang = 'pl-PL' then Exit('Offline: tylko lokalnie %s; online AI przyspiesza %s');
    if ALang = 'ar-SA' then Exit('دون اتصال: يعمل %s محلياً فقط؛ وعند الاتصال يسرّع %s');
    if ALang = 'th-TH' then Exit('ออฟไลน์: ใช้เฉพาะ %s ในเครื่อง; ออนไลน์จะช่วยเร่ง %s');
    if ALang = 'vi-VN' then Exit('Ngoại tuyến: chỉ dùng %s cục bộ; khi có mạng sẽ tăng tốc %s');
    Exit('Offline: local %s only; AI accelerates %s when online');
  end;
  if AKey = 'hb.ics.pure_on' then
  begin
    if ALang = 'zh-TW' then Exit('純工具態 · 開');
    if ALang = 'ja-JP' then Exit('純ツール · ON');
    if ALang = 'ko-KR' then Exit('도구 전용 · 켜짐');
    if ALang = 'de-DE' then Exit('Werkzeug · AN');
    if ALang = 'fr-FR' then Exit('Outil pur · ON');
    if ALang = 'es-ES' then Exit('Solo herr. · ON');
    if ALang = 'it-IT' then Exit('Solo strum. · ON');
    if ALang = 'pt-BR' then Exit('Só ferram. · ON');
    if ALang = 'ru-RU' then Exit('Только инстр.');
    if ALang = 'nl-NL' then Exit('Alleen tool · AAN');
    if ALang = 'pl-PL' then Exit('Narzędzie · WŁ');
    if ALang = 'ar-SA' then Exit('أداة فقط · مفعل');
    if ALang = 'th-TH' then Exit('เครื่องมือ · เปิด');
    if ALang = 'vi-VN' then Exit('Công cụ · BẬT');
    Exit('Pure Tool · ON');
  end;
  if AKey = 'hb.ics.switch_pure' then
  begin
    if ALang = 'zh-TW' then Exit('切回純工具');
    if ALang = 'ja-JP' then Exit('純ツールモード');
    if ALang = 'ko-KR' then Exit('도구 전용 모드');
    if ALang = 'de-DE' then Exit('Nur Werkzeug');
    if ALang = 'fr-FR' then Exit('Mode outil pur');
    if ALang = 'es-ES' then Exit('Solo herramienta');
    if ALang = 'it-IT' then Exit('Solo strumento');
    if ALang = 'pt-BR' then Exit('Só ferramenta');
    if ALang = 'ru-RU' then Exit('Без ИИ');
    if ALang = 'nl-NL' then Exit('Alleen tool');
    if ALang = 'pl-PL' then Exit('Tylko narzędzie');
    if ALang = 'ar-SA' then Exit('وضع الأداة فقط');
    if ALang = 'th-TH' then Exit('โหมดเครื่องมือ');
    if ALang = 'vi-VN' then Exit('Chỉ công cụ');
    Exit('Pure Tool');
  end;
  if AKey = 'hb.status.pure' then
  begin
    if ALang = 'zh-TW' then Exit('純工具直控 · 0 AI');
    if ALang = 'ja-JP' then Exit('純ツール · 0 AI');
    if ALang = 'ko-KR' then Exit('도구 전용 · 0 AI');
    if ALang = 'de-DE' then Exit('Werkzeug · 0 AI');
    if ALang = 'fr-FR' then Exit('Outil pur · 0 AI');
    if ALang = 'es-ES' then Exit('Solo herr. · 0 AI');
    if ALang = 'it-IT' then Exit('Solo strum. · 0 AI');
    if ALang = 'pt-BR' then Exit('Só ferram. · 0 AI');
    if ALang = 'ru-RU' then Exit('Без ИИ · 0 AI');
    if ALang = 'nl-NL' then Exit('Tool · 0 AI');
    if ALang = 'pl-PL' then Exit('Narzędzie · 0 AI');
    if ALang = 'ar-SA' then Exit('أداة فقط · 0 AI');
    if ALang = 'th-TH' then Exit('เครื่องมือ · 0 AI');
    if ALang = 'vi-VN' then Exit('Công cụ · 0 AI');
    Exit('Pure Tool · 0 AI');
  end;
  if AKey = 'hb.status.rule' then
  begin
    if ALang = 'zh-TW' then Exit('規則輔助');
    if ALang = 'ja-JP' then Exit('ルール補助');
    if ALang = 'ko-KR' then Exit('규칙 보조');
    if ALang = 'de-DE' then Exit('Regelhilfe');
    if ALang = 'fr-FR' then Exit('Aide règles');
    if ALang = 'es-ES' then Exit('Ayuda reglas');
    if ALang = 'it-IT' then Exit('Aiuto regole');
    if ALang = 'pt-BR' then Exit('Ajuda regras');
    if ALang = 'ru-RU' then Exit('По правилам');
    if ALang = 'nl-NL' then Exit('Regelhulp');
    if ALang = 'pl-PL' then Exit('Reguły');
    if ALang = 'ar-SA' then Exit('مساعدة قواعد');
    if ALang = 'th-TH' then Exit('ช่วยตามกฎ');
    if ALang = 'vi-VN' then Exit('Hỗ trợ quy tắc');
    Exit('Rule Assist');
  end;
  if AKey = 'hb.status.collab' then
  begin
    if ALang = 'zh-TW' then Exit('協同會意');
    if ALang = 'ja-JP' then Exit('協調アシスト');
    if ALang = 'ko-KR' then Exit('협업 보조');
    if ALang = 'de-DE' then Exit('Assistent');
    if ALang = 'fr-FR' then Exit('Mode guidé');
    if ALang = 'es-ES' then Exit('Modo guiado');
    if ALang = 'it-IT' then Exit('Modalità guidata');
    if ALang = 'pt-BR' then Exit('Modo guiado');
    if ALang = 'ru-RU' then Exit('Помощник');
    if ALang = 'nl-NL' then Exit('Begeleid');
    if ALang = 'pl-PL' then Exit('Asystent');
    if ALang = 'ar-SA' then Exit('الوضع التعاوني');
    if ALang = 'th-TH' then Exit('โหมดแนะนำ');
    if ALang = 'vi-VN' then Exit('Chế độ gợi ý');
    Exit('Guided Mode');
  end;
  if AKey = 'hb.input.select_placeholder' then
  begin
    if ALang = 'zh-TW' then Exit('請選擇...');
    if ALang = 'ja-JP' then Exit('選択...');
    if ALang = 'ko-KR' then Exit('선택...');
    if ALang = 'de-DE' then Exit('Auswählen...');
    if ALang = 'fr-FR' then Exit('Choisir...');
    if ALang = 'es-ES' then Exit('Seleccionar...');
    if ALang = 'it-IT' then Exit('Seleziona...');
    if ALang = 'pt-BR' then Exit('Selecionar...');
    if ALang = 'ru-RU' then Exit('Выбрать...');
    if ALang = 'nl-NL' then Exit('Selecteer...');
    if ALang = 'pl-PL' then Exit('Wybierz...');
    if ALang = 'ar-SA' then Exit('اختر...');
    if ALang = 'th-TH' then Exit('เลือก...');
    if ALang = 'vi-VN' then Exit('Chọn...');
    Exit('Select...');
  end;
  Result := ADefaultZh;
end;

end.
