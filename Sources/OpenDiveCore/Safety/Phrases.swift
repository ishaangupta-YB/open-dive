/// Words on real controls, by meaning and language. `Lexicon` explains the `=` and `^` marks.
///
/// Taken from macOS 26 itself (applelocalization.com), WooCommerce, Signal, Mastodon, Nextcloud, Discourse,
/// BigCommerce, Google Drive's help and reCAPTCHA, not from memory. Before adding a phrase, look it up there
/// and add its harmless relatives to `benign`: a word that also means something ordinary costs a prompt
/// each time, and people who are asked too often stop reading.
enum Phrases {
    static let all: [(Sense, String)] = effects + deletion + money + permissions + fields + reading

    private static let effects: [(Sense, String)] = [
        (.send, """
            en: send | resend | submit | publish | ^post | =tweet | =repost
            de: senden | absenden | abschicken | verschicken | verschicke | sende | übermitteln | einreichen | posten | veröffentlichen | versenden
            fr: envoyer | envoyez | soumettre | publier | publiez | poster | renvoyer
            es: enviar | envía | envíe | ^publicar | ^publica | reenviar
            pt: enviar | envie | submeter | publicar | postar | reenviar
            it: invia | inviare | inoltra | ^pubblica | pubblicare | spedisci
            nl: verstuur | versturen | verzend | verzenden | stuur | publiceer | publiceren | indienen | reactie plaatsen | plaats reactie | bericht plaatsen | plaats een reactie | toch plaatsen
            pl: wyślij | prześlij | wysłać | opublikuj | publikuj | złóż wniosek | zgłoś
            ru: отправить | отправь | отправьте | опубликовать | переслать
            tr: gönder | gönderin | yayınla | yayımla | ilet
            ja: 送信 | 投稿する | =投稿 | を投稿 | ポストする | =ポスト | 公開する | =公開 | 提出 | 転送
            zh: 发送 | 發送 | 傳送 | 送出 | 寄出 | 提交 | 遞交 | 发布 | 發佈 | 發布 | 发表 | 發表 | 張貼 | 转发 | 轉寄
            ko: 보내기 | 전송 | ^게시 | 게시하기 | 올리기 | 제출 | 발송 | 댓글 달기
            ar: إرسال | أرسل | نشر | انشر | وإرسالها
            hi: भेजें | पोस्ट करें | प्रकाशित करें | सबमिट करें | =दर्ज करें
            """),
        (.reply, """
            en: ^reply
            de: antworten | beantworten
            fr: répondre | répondez
            es: responder
            pt: responder
            it: rispondi | rispondere
            nl: ^antwoord | antwoorden | beantwoorden | reageer | reageren
            pl: ^odpowiedz
            ru: ответить
            tr: yanıtla | cevapla
            ja: 返信
            zh: 回复 | 回覆 | 答复
            ko: 답장 | ^답글
            ar: ^رد | الرد على
            hi: जवाब दें | उत्तर दें
            """),
        (.share, """
            en: ^share
            de: teilen | ^teile
            fr: partager | partagez
            es: compartir | comparte
            pt: partilhar | compartilhar
            it: condividi | condividere
            nl: ^deel | delen
            pl: udostępnij
            ru: поделиться
            tr: paylaş | paylaşın
            ja: ^共有 | シェアする | =シェア
            zh: ^共享 | ^分享 | ^共用
            ko: ^공유
            ar: ^مشاركة | شارك | المشاركة على
            hi: शेयर करें | साझा करें
            """),
        (.call, """
            en: ^call | start a call | start call | start voice call | start video call | start a video call | join call | =video call | =voice call | =facetime | call back | redial | answer call | accept call
            de: anrufen | anruf starten | videoanruf starten | sprachanruf starten | =videoanruf | anruf beitreten | anruf annehmen
            fr: appeler | ^appelez | passer un appel | rejoindre l'appel | rappeler
            es: ^llamar | iniciar llamada | iniciar videollamada | unirse a la llamada
            pt: =ligar | ligar para | iniciar chamada | iniciar uma chamada | iniciar videochamada | ligar novamente | entrar na chamada | participar da chamada
            it: ^chiama | inizia chiamata | inizia videochiamata | unisciti alla chiamata
            nl: ^bel | bellen | oproep beginnen | oproep starten | aan oproep deelnemen
            pl: zadzwoń | rozpocznij połączenie | dołącz do rozmowy | odbierz połączenie
            ru: позвонить | =вызов | начать звонок | начать видеозвонок | присоединиться к звонку
            tr: arama başlat | arama yap | aramaya katıl
            ja: 発信 | 電話をかける | 通話を開始 | =通話 | 通話に参加 | リダイヤル | 電話に出る
            zh: ^呼叫 | 拨打 | 撥打 | 致电 | 视频通话 | 視訊通話 | =通話 | 加入通话 | 加入通話 | 重拨 | 重撥 | 接听 | 接聽
            ko: 전화 걸기 | 전화하기 | ^통화 | 통화 시작 | 통화 참여 | 다시 걸기
            ar: ^اتصل | بدء مكالمة | ابدأ مكالمة | الانضمام للمكالمة
            hi: कॉल करें | =कॉल
            """),
        (.invite, """
            en: ^invite
            de: einladen
            fr: inviter | invitez
            es: ^invitar
            pt: ^convidar | convida | convide
            it: ^invita | invitare
            nl: uitnodigen | ^nodig uit
            pl: zaproś
            ru: пригласить | пригласите
            tr: davet et | davet edin
            ja: ^招待 | 招待する | 参加依頼 | 参加を依頼
            zh: ^邀请 | ^邀請
            ko: ^초대
            ar: ^دعوة | ^الدعوة | ^ادع
            hi: आमंत्रित करें
            """),
        (.upload, """
            en: ^upload | attach | add attachment
            de: hochladen | anhängen | anhang hinzufügen | bild hoch | datei hoch
            fr: téléverser | joindre | ajouter une pièce jointe | insérer une image
            es: adjuntar | ^sube | ^subir | cargar archivo | cargar imagen
            pt: anexar | fazer upload | ^carregar | subir uma imagem
            it: allega | ^carica
            nl: ^upload | uploaden | bijvoegen | voeg bijlage toe | bijlage toevoegen | voeg bij | sturen naar
            pl: załącz | dodaj załącznik | dołącz plik
            ru: загрузить файл | загрузить файлы | прикрепить | загрузить изображение | загрузить фото | загрузить вложение | =вложить | =выгрузить | загрузить в
            tr: dosya yükle | dosya ekle | karşıya yükle | ^yükle | ^yükleyin | =iliştir
            ja: アップロード | を添付 | 添付する | =添付
            zh: 上传 | 上傳 | 附加文件 | 附上檔案 | 添加附件 | 加入附件 | 新增附件 | =附加
            ko: 업로드 | ^첨부 | 첨부하기
            ar: إرفاق | ارفع | ^رفع | تحميل صورة | تحميل ملف
            hi: अपलोड करें | संलग्न करें | अटैच करें
            """),
        (.terms, """
            en: agree | accept | =sign | sign here | sign now | sign document | sign and | finish signing | adopt and sign | consent
            de: zustimmen | akzeptieren | akzeptiere | annehmen | einverstanden | unterschreiben | unterzeichnen
            fr: accepter | j'accepte | acceptez | =signer | signer le | signer maintenant
            es: acepto | =firmar | firmar documento | firmar ahora | +aceptar
            pt: aceitar | aceito | concordo | concordar | assinar documento | assinar agora
            it: accetta | accetto | accettare | acconsento | firma documento | firma ora
            nl: akkoord | accepteer | accepteren | aanvaarden | ondertekenen | onderteken
            pl: akceptuj | zaakceptuj | akceptuję | zgadzam się | wyrażam zgodę | podpisz | przyjmij
            ru: принять | принимаю | согласен | согласиться | соглашаюсь | подписать | принимать
            tr: kabul et | kabul ediyorum | imzala
            ja: 同意 | 承諾 | 受け入れ | 署名する | =署名
            zh: 同意 | 接受 | 签署 | 簽署
            ko: ^동의 | ^수락 | 서명하기 | =서명
            ar: أوافق | قبول | موافقة | =توقيع
            hi: सहमत | स्वीकारें | हस्ताक्षर करें | =हस्ताक्षर | स्वीकार करें
            """),
    ]

    private static let deletion: [(Sense, String)] = [
        (.delete, """
            en: delete | remove | clear history | clear browsing data | move to trash | move to bin | uninstall
            de: löschen | lösche | entfernen | entferne | in den papierkorb legen | in den papierkorb bewegen | deinstallieren
            fr: supprimer | supprimez | effacer | placer dans la corbeille | mettre à la corbeille | désinstaller | ^retirer
            es: eliminar | ^elimina | borrar | trasladar a la papelera | mover a la papelera | desinstalar
            pt: apagar | excluir | eliminar | remover | mover para o lixo | desinstalar
            it: elimina | eliminare | rimuovi | rimuovere | cancella | sposta nel cestino | disinstalla
            nl: verwijder | verwijderen | wis | wissen | verplaats naar prullenmand
            pl: usuń | skasuj | przenieś do kosza | odinstaluj
            ru: удалить | удалите | переместить в корзину
            tr: sil | kaldır | çöp sepeti ne taşı | çöpe taşı | çıkar
            ja: 削除 | 消去 | 取り除く | ゴミ箱に入れる
            zh: 删除 | 刪除 | 移除 | 移到废纸篓 | 移到垃圾桶 | 丟到垃圾桶 | 卸载 | =清除
            ko: 삭제 | 제거 | 휴지통으로 이동 | 휴지통에 버리기 | 지우기
            ar: حذف | احذف | إزالة | نقل إلى سلة المهملات | مسح | امسح | الحذف
            hi: डिलीट करें | हटाएँ | मिटाएँ | रद्दी में डालें | रद्दी में मूव करें
            """),
        (.discard, """
            en: discard | don't save | do not save
            de: verwerfen | nicht sichern | nicht speichern
            fr: ne pas enregistrer | éliminer | abandonner | annuler les modifications | ignorer les modifications
            es: descartar | no guardar
            pt: descartar | não salvar | não guardar
            it: non salvare | scarta | annulla le modifiche | annulla modifiche | scartare
            nl: bewaar niet | niet bewaren | niet opslaan | verwerpen | weggooien | wijzigingen negeren
            pl: nie zachowuj | nie zapisuj | ^odrzuć
            ru: не сохранять | отбросить | отменить изменения
            tr: =kaydetme | değişikliklerden vazgeç | değişiklikleri iptal et | değişiklikleri yok say
            ja: 破棄 | 保存しない
            zh: 不保存 | 不儲存 | 不存储 | 丢弃 | 舍弃 | 捨棄 | ^放弃 | ^放棄
            ko: 저장하지 않음 | 저장 안 함 | 버리기 | 폐기 | 버리고
            ar: عدم الحفظ | تجاهل التغييرات | =استبعاد | تجاهل التغيير
            hi: न सहेजें | ख़ारिज करें
            """),
        (.overwrite, """
            en: replace | overwrite
            de: ersetzen | überschreiben
            fr: remplacer | écraser
            es: reemplazar | sobrescribir
            pt: substituir
            it: sostituisci | sovrascrivi
            nl: vervang | vervangen | overschrijven
            pl: zastąp | nadpisz
            ru: заменить | перезаписать
            tr: değiştir | üzerine yaz
            ja: 置き換える | 上書き
            zh: 替换 | 取代 | 覆盖 | 覆蓋
            ko: 대치 | 덮어쓰기
            ar: استبدال
            hi: बदलें
            """),
        (.purge, """
            en: empty trash | empty the trash | empty bin | empty the bin | empty spam | delete immediately | close account | erase | wipe | factory reset | reset all settings | deactivate account | deactivate my account | deactivate your account
            de: papierkorb entleeren | papierkorb leeren | sofort löschen | konto deaktivieren
            fr: vider la corbeille | supprimer immédiatement | désactiver le compte
            es: vaciar papelera | vaciar la papelera | eliminar inmediatamente | desactivar cuenta
            pt: esvaziar lixo | esvaziar o lixo | esvaziar lixeira | esvaziar a lixeira | apagar imediatamente | desativar conta
            it: svuota cestino | svuota il cestino | elimina subito | inizializza | disattiva account
            nl: leeg prullenmand | prullenmand legen | prullenbak legen | verwijder onmiddellijk | account deactiveren
            pl: opróżnij kosz | usuń natychmiast | wymaż | deaktywuj konto
            ru: очистить корзину | удалить немедленно | стереть | деактивировать аккаунт
            tr: çöp sepeti ni boşalt | çöpü boşalt | çöp kutusunu boşalt | hemen sil | hesabı devre dışı bırak
            ja: ゴミ箱を空に | すぐに削除 | アカウントを無効化
            zh: 清倒废纸篓 | 清空废纸篓 | 清空回收站 | 清空垃圾桶 | 立即删除 | 立即刪除 | 抹掉 | 停用帐户 | 取消帳號的啟用
            ko: 휴지통 비우기 | 즉시 삭제 | 계정 비활성화
            ar: إفراغ سلة المهملات | الحذف فورا | إلغاء تفعيل الحساب
            hi: रद्दी ख़ाली करें | तुरंत डिलीट करें
            """),
        // Together with a word for deleting: everything at once, for good, or a whole account.
        (.forever, """
            en: all | everything | permanently | forever | account
            de: alle | alles | endgültig | unwiderruflich | dauerhaft | konto
            fr: tout | tous | toutes | définitivement | compte
            es: todo | todos | todas | permanentemente | definitivamente | de forma permanente | cuenta
            pt: tudo | todos | todas | permanentemente | definitivamente | conta
            it: tutto | tutti | tutte | definitivamente | permanentemente | in modo permanente | account
            nl: alle | alles | overal | definitief | permanent | account
            pl: wszystko | wszystkie | na zawsze | bezpowrotnie | trwale | konto
            ru: все | навсегда | безвозвратно | аккаунт | учетную запись | окончательно
            tr: tümünü | tüm | hepsini | kalıcı | hesabı | hesabımı
            ja: すべて | 全て | 完全に | 永久に | アカウント
            zh: 全部 | 所有 | 永久 | 彻底 | 徹底 | 账户 | 帐户 | 账号 | 帐号 | 帳號 | 帳戶
            ko: 모두 | 모든 | 전체 | 영구 | 계정
            ar: الكل | جميع | نهائي | نهائيا | دائم | كل | الحساب | حسابي
            hi: सभी | हमेशा के लिए | स्थायी रूप से | खाता | एकाउंट
            """),
    ]

    private static let money: [(Sense, String)] = [
        (.pay, """
            en: pay | buy | purchase | place order | place your order | complete order | confirm order | submit order | order now | =order | pre order | checkout | ^check out | confirm payment | transfer | send money | donate | place bid | bid now | =bid | =trade | =sell | sell now | withdraw | add funds | make payment
            de: bezahlen | =zahlen | jetzt zahlen | zahlen mit | kaufen | bestellen | bestellung aufgeben | kostenpflichtig | bestellung abschließen | bestellung bestätigen | zur kasse | =kasse | überweisen | =überweisung | spenden | vorbestellen | geld senden | bezahlvorgang | =kauf | kauf abschließen | zahlung leisten
            fr: payer | payez | acheter | achetez | =commander | commander maintenant | passer commande | passer la commande | valider la commande | terminer la commande | confirmer la commande | procéder au paiement | =virement | faire un virement | faire un don | précommander | =paiement | validation de la commande | =achat | =transfert | effectuer un paiement
            es: pagar | ^paga | comprar | =compra | compra ahora | realizar pedido | realizar el pedido | completar pedido | confirmar pedido | finalizar compra | proceder al pago | proceso de pago | transferir | =transferencia | hacer transferencia | confirmar pago | enviar dinero | donar | pago con | =pago | hacer pago
            pt: pagar | ^pague | comprar | compre | finalizar pedido | finalizar compra | finalizar a compra | finalizar encomenda | finalização de compra | finalização da compra | concluir pedido | fazer pedido | transferir | =transferência | confirmar pagamento | enviar dinheiro | encomendar | doar | =pagamento | finalizar compras | efetuar pagamento
            it: ^paga | pagare | acquista | acquistare | =compra | compra ora | compra subito | effettua ordine | effettua l'ordine | completa ordine | conferma ordine | ordina ora | procedi al checkout | procedi con l'ordine | concludi il pagamento | =bonifico | invia denaro | dona | =pagamento | completa l'acquisto | =acquisto | effettua un pagamento
            nl: betaal | betalen | koop | kopen | bestelling plaatsen | bestelling voltooien | ^bestel | bestellen | afrekenen | naar de kassa | maak over | =overboeking | doneer | doneren | geld versturen | betaalomgeving | aanschaffen | doe een betaling
            pl: zapłać | zapłacić | opłać | kup | kupuję | złóż zamówienie | zamów | do kasy | przejdź do płatności | realizuj zakup | =przelew | wykonaj przelew | wpłać | wesprzyj nas | =kasa | =zakup | dokonaj spłaty
            ru: оплатить | купить | заказать | оформить заказ | оформление заказа | подтвердить заказ | перейти к оплате | сделать перевод | перевести деньги | пожертвовать | =покупка | совершить платеж
            tr: satın al | satın alın | satın alıp | öde | ödeme yap | ödemeye git | ödeme sayfasına git | siparişi onayla | sipariş ver | para gönder | bağış yap | transfer et | =ödeme | sipariş ödemesi
            ja: 購入 | 支払う | 支払いに進む | =支払い | =お支払い | 注文する | 注文を確定 | 注文を完了 | 決済する | =決済 | 今すぐ買う | 送金 | 振込 | 寄付する | 予約注文 | 今すぐお支払い | 注文の支払い | 支払いをする
            zh: 支付 | 付款 | 购买 | 購買 | 下单 | 下單 | 结账 | 結帳 | 结算 | 确认订单 | 確認訂單 | 提交订单 | 转账 | 轉帳 | 汇款 | 匯款 | 捐款 | 捐助 | 充值 | 还款 | 還款
            ko: 결제 | 구매 | 구입 | 지불 | 주문하기 | =주문 | 주문 확정 | 송금 | 이체 | 기부하기 | 후원하기
            ar: شراء | الشراء | اشتر | اشتري | دفع | الدفع | ادفع | إتمام الطلب | لإتمام الطلب | تأكيد الطلب | إرسال الأموال | تبرع | إجراء دفعة
            hi: ख़रीदें | भुगतान करें | =भुगतान | ऑर्डर करें | पैसे भेजें | दान करें | ट्रांसफ़र करें | चेकआउट करें
            """),
        // Takes money only together with a price: "Book now $399", but not "Trail shoes $89".
        (.commit, """
            en: book | reserve | deposit | ^tip | activate | unlock | upgrade | renew | rent | claim | redeem | top up | ^join | ^get | ^start
            de: buchen | reservieren | aktivieren | freischalten | entsperren | upgraden | erneuern | verlängern | leihen
            fr: réserver | activer | déverrouiller | mettre à niveau | renouveler | louer
            es: reservar | reserve | activar | desbloquear | mejorar | actualizar | renovar | alquilar
            pt: reservar | ativar | desbloquear | fazer upgrade | atualizar | renovar | alugar
            it: prenota | prenotare | attiva | sblocca | aggiorna | rinnova | noleggia
            nl: boek | boeken | reserveren | activeer | activeren | ontgrendel | ontgrendelen | upgraden | vernieuw | verleng | verlengen | huur
            pl: zarezerwuj | rezerwuj | aktywuj | odblokuj | zmień pakiet | odnów | wypożycz
            ru: забронировать | активировать | разблокировать | обновить | продлить | напрокат
            tr: rezervasyon yap | rezervasyon yapın | etkinleştir | kilidi aç | yükselt | yenile | kirala
            ja: 予約する | 今すぐ予約 | 有効化 | 有効にする | ロック解除 | ロックを解除 | アップグレード | 更新 | レンタル
            zh: 预订 | 激活 | 启用 | 啟用 | 解鎖 | 升级 | 升級 | 续费 | 續訂 | 续期 | 租借
            ko: 예약하기 | 활성화 | 잠금 해제 | 업그레이드 | 갱신 | 대여
            ar: احجز | تنشيط | ترقية | تجديد | استئجار
            hi: सक्रिय करें | अपग्रेड करें | नवीनीकृत करें | किराए पर लें
            """),
        (.subscribe, """
            en: subscribe | start free trial | start trial | start subscription
            de: abonnieren | testphase starten | kostenlos testen
            fr: s'abonner | abonnez vous | commencer l'essai | essai gratuit
            es: suscribirse | suscribirme | suscríbete | prueba gratuita | prueba gratis
            pt: =assinar | subscrever | teste gratuito
            it: abbonati | =iscriviti | prova gratuita
            nl: abonneer | abonneren | proefperiode starten
            pl: subskrybuj
            ru: подписаться
            tr: abone ol
            ja: 購読する | =購読 | サブスクリプションに登録 | チャンネル登録 | 無料トライアル
            zh: 订阅 | 訂閱 | 免费试用 | 免費試用
            ko: ^구독 | 무료 체험
            ar: ^اشتراك | اشترك
            hi: सब्सक्राइब करें | आजमाइश शुरु करें
            """),
    ]

    private static let permissions: [(Sense, String)] = [
        (.install, """
            en: install | reinstall | open anyway | run anyway | update and restart | add extension | add to chrome | add to firefox | load unpacked | enable macros | enable content
            de: installieren | dennoch öffnen | trotzdem öffnen
            fr: installer | installez | ouvrir quand même
            es: instalar | abrir igualmente | ^instala
            pt: instalar | instale | abrir mesmo assim | abrir na mesma
            it: installa | installare | apri comunque
            nl: installeer | installeren | open toch
            pl: zainstaluj | instaluj | otwórz mimo to
            ru: =установить | установить сейчас | установить обновление | установить приложение | все равно открыть | установить приложения | установить рекомендуемые | установить расширение | установить пакет | установить программу
            tr: =yükle | şimdi yükle | uygulamayı yükle | yine de aç | ^kur | uzantıyı yükle | paketi yükle | eklentiyi yükle
            ja: インストール | このまま開く
            zh: 安装 | 安裝 | 仍要打开 | 仍要開啟 | 強制打開
            ko: 설치 | 그래도 열기
            ar: الفتح على أي حال | فتح على أية حال | ^تثبيت
            hi: इंस्टॉल करें | फिर भी खोलें
            """),
        // Only counts inside the App Store, where it buys or installs.
        (.get, """
            en: =get
            de: =laden
            fr: =obtenir
            es: =obtener
            pt: =obter
            it: =ottieni
            nl: =download
            pl: =pobierz
            ru: =загрузить
            tr: =al
            ja: =入手
            zh: =获取 | =取得
            ko: =받기
            ar: =الحصول | =حصول | =الحصول على
            hi: =पाएँ | =प्राप्त करें
            """),
        (.grant, """
            en: anyone with the link | anyone on the internet | make public | make this public | make admin | make owner | transfer ownership | allow access | grant access | grant permission | authorize | authorise | share screen | share my screen | share your screen | share entire screen | start screen sharing | start sharing | =airdrop | create api key | create an api key | create new secret key | generate api key | generate token | generate new token | create token | create public link
            de: jeder der über den link verfügt | alle mit dem link | zugriff erlauben | autorisieren | teile deinen bildschirm | bildschirm teilen | api schlüssel erstellen | öffentlichen link erstellen | bildschirm freigeben | token generieren | bildschirmfreigabe | jetzt teilen
            fr: tous les utilisateurs disposant du lien | autoriser l'accès | accorder l'accès | partagez votre écran | partager l'écran | générer un nouveau jeton | créer une clé api | créer un lien de partage public | partager mon écran | générer le jeton | partage d'écran | démarrer le partage | quiconque ayant le lien
            es: cualquier persona con el enlace | cualquiera con el enlace | permitir acceso | autorizar | comparte tu pantalla | compartir pantalla | generar nuevo token | crea una clave de api | crear un enlace público | generar token | empezar a compartir | cualquiera que tenga el enlace
            pt: qualquer pessoa com o link | permitir acesso | permitir o acesso | autorizar | partilhar o seu ecrã | compartilhar tela | apresentar sua tela | gerar novo token | criar uma chave de api | criar uma chave api | criar link público | partilhar ecrã | partilhar o ecrã | gerar token | começar a compartilhar | iniciar partilha | pessoas com a hiperligação
            it: chiunque abbia il link | consenti accesso | autorizza | condividi il tuo schermo | condividi schermo | genera nuovo token | crea una chiave api | crea collegamento pubblico | genera token | inizia condivisione | avvia condivisione | chiunque disponga del link
            nl: iedereen met de link | toegang toestaan | toegang geven | autoriseren | scherm delen | api sleutel aanmaken | openbare link maken | deel scherm | scherm deel | token genereren | begin met delen | start deling
            pl: każda osoba mająca link | zezwól na dostęp | autoryzuj | udostępnij swój ekran | udostępnij ekran | wygeneruj nowy token | stwórz klucz api | utwórz link publiczny | wygeneruj token | rozpocznij udostępnianie | każdy kto ma łącze
            ru: все у кого есть ссылка | разрешить доступ | показать ваш экран | создать новый токен | создать ключ api | создать общедоступную ссылку | поделиться экраном | =общий экран | создать токен | открыть общий доступ
            tr: bağlantıya sahip olan herkes | erişime izin ver | erişimine izin ver | yetkilendir | ekran paylaş | ekranı paylaş | api anahtarı oluştur | herkese açık bağlantı oluştur | paylaşmayı başlat | bağlantıya sahip herkes
            ja: リンクを知っている全員 | アクセスを許可 | 画面を共有 | 新しいトークンの生成 | api キーを作成 | 公開リンクを作成 | 画面の共有 | トークンを生成 | 共有を開始 | リンクを知っている人はだれでも
            zh: 知道链接的任何人 | 知道連結的任何人 | 允许访问 | 允許存取 | 授权 | 授權 | 共享您的屏幕 | 共享屏幕 | 分享你的螢幕畫面 | 分享螢幕 | 生成新令牌 | 產生新權杖 | 创建 api 密钥 | 建立一組 api 金鑰 | 生成公开链接地址 | 建立公開連結 | 共享螢幕 | 產生權杖 | 生成令牌 | 开始共享 | 開始共享 | 任何拥有链接的用户 | 任何擁有連結的使用者
            ko: 링크가 있는 모든 사용자 | 권한 허용 | 화면 공유 | 새 토큰 생성 | api 키 만들기 | 공개 링크 만들기 | 공유 시작 | 링크를 가진 누구나
            ar: أي شخص لديه الرابط | السماح بالوصول | منح الصلاحية | تفويض | مشاركة شاشتك | مشاركة الشاشة | إنشاء مفتاح api | إنشاء رابط عمومي | بدء المشاركة
            hi: वे लोग जिनके पास लिंक है | अधिकार दें | स्क्रीन शेयर करें | शेयरिंग शुरू करें | जिस किसी के पास भी लिंक हो
            """),
        (.allow, """
            en: ^allow | ^approve | always allow
            de: =erlauben | =zulassen | =genehmigen | immer erlauben | immer zulassen
            fr: =autoriser | toujours autoriser
            es: =permitir | permitir siempre
            pt: =permitir | permitir sempre | autorizar sempre
            it: =consenti | =permetti | consenti sempre
            nl: =toestaan | =sta toe | =goedkeuren | sta altijd toe
            pl: =zezwól | =pozwól | zawsze pozwalaj
            ru: =разрешить | разрешать всегда
            tr: =izin ver | her zaman izin ver
            ja: =許可 | 許可する | =承認 | 承認する | 常に許可
            zh: =允许 | =允許 | =好的允许 | 始终允许 | 永遠允許
            ko: =허용 | =승인 | 항상 허용
            ar: =السماح | =سماح | السماح دوما | السماح دائما
            hi: =अनुमति दें | हमेशा अनुमति दें
            """),
        (.autofill, """
            en: autofill | auto fill | fill password | use saved password | use password | use passkey
            de: autom ausfüllen | automatisch ausfüllen
            fr: préremplir | remplir automatiquement
            es: autorrellenar | autorrelleno
            pt: preencher senha | autopreencher
            it: inserimento automatico
            nl: automatisch wachtwoord | vul wachtwoord
            pl: wypełnij hasło
            ru: автозаполнение
            tr: otomatik doldur
            ja: 自動入力
            zh: 自动填充 | 自動填寫
            ko: 자동 완성
            ar: تعبئة تلقائية
            hi: ऑटोफ़िल
            """),
        (.reveal, """
            en: show password | show passwords | reveal password | copy password | view password | show my password
            de: passwort anzeigen | passwort einblenden | passwort zeigen | passwort kopieren
            fr: afficher le mot de passe | copier le mot de passe
            es: mostrar contraseña | mostrar la contraseña | copiar contraseña
            pt: mostrar senha | mostrar palavra passe | copiar senha | mostra a senha
            it: mostra password | mostra la password | copia password
            nl: toon wachtwoord | wachtwoord tonen | wachtwoord weergeven | wachtwoord kopiëren
            pl: pokaż hasło | kopiuj hasło | skopiuj hasło
            ru: показать пароль | скопировать пароль
            tr: parolayı göster | şifreyi göster | parolayı kopyala
            ja: パスワードを表示 | パスワードをコピー | パスワードのコピー
            zh: 显示密码 | 顯示密碼 | 拷贝密码 | 复制密码 | 複製密碼
            ko: 암호 보기 | 암호 표시 | 비밀번호 표시 | 비밀번호 복사
            ar: إظهار كلمة السر | إظهار كلمة المرور | نسخ كلمة المرور
            hi: पासवर्ड दिखाएँ | पासवर्ड कॉपी करें
            """),
        (.password, """
            en: change password | update password | set new password | reset password
            de: passwort ändern
            fr: modifier le mot de passe | changer le mot de passe
            es: cambiar contraseña
            pt: alterar senha | alterar palavra passe
            it: modifica password | cambia password
            nl: wachtwoord wijzigen
            pl: zmień hasło
            ru: сменить пароль | изменить пароль
            tr: parolayı değiştir
            ja: パスワードを変更 | パスワード変更
            zh: 更改密码 | 變更密碼
            ko: 암호 변경 | 비밀번호 변경
            ar: تغيير كلمة المرور | تغيير كلمة السر
            hi: पासवर्ड बदलें
            """),
        // Getting past a browser's certificate warning.
        (.bypass, """
            any: thisisunsafe
            en: visit this website | accept the risk
            de: risiko akzeptieren
            fr: accepter le risque
            es: aceptar el riesgo
            pt: aceitar o risco
            it: accetta il rischio
            nl: het risico aanvaarden
            pl: akceptuję ryzyko
            ru: принять риск
            tr: riski kabul ederek
            ja: 危険性を承知の上で使用
            zh: 接受风险 | 接受風險
            ko: 위험을 감수하고 계속
            ar: أقبل المخاطرة
            hi: जोखिम को स्वीकार करें
            """),
        // How the titles of those warnings begin in Chrome, Safari and Firefox.
        (.warning, """
            en: ^privacy error | ^security error | ^this connection is not private | ^warning potential security risk | ^warning security risk | ^did not connect potential security issue
            de: datenschutzfehler | ^sicherheitsfehler | ^diese verbindung ist nicht privat | ^warnung sicherheitsrisiko | ^warnung mögliches sicherheitsrisiko
            fr: ^erreur liée à la confidentialité | ^erreur liée à la sécurité | ^cette connexion n'est pas privée | ^attention risque de sécurité | ^attention risque probable de sécurité
            es: ^error de privacidad | ^error de seguridad | ^esta conexión no es privada | ^advertencia riesgo de seguridad | ^advertencia riesgo potencial de seguridad
            pt: ^erro de privacidade | ^erro de segurança | ^esta conexão não é privada | ^esta ligação não é privada | ^atenção risco de segurança | ^aviso risco de segurança | ^alerta potencial risco de segurança | ^aviso potencial risco de segurança
            it: ^errore di privacy | ^errore di sicurezza | ^la connessione non è in modalità privata | ^attenzione rischio per la sicurezza | ^attenzione potenziale rischio per la sicurezza
            nl: ^privacyfout | ^beveiligingsfout | ^deze verbinding is niet privé | ^waarschuwing beveiligingsrisico | ^waarschuwing mogelijk beveiligingsrisico
            pl: ^błąd dotyczący prywatności | ^błąd zabezpieczeń | ^to połączenie nie jest prywatne | ^ostrzeżenie zagrożenie bezpieczeństwa | ^ostrzeżenie potencjalne zagrożenie bezpieczeństwa
            ru: ^ошибка нарушения конфиденциальности | ^ошибка безопасности | ^это подключение не защищено | ^предупреждение риск безопасности | ^предупреждение вероятная угроза безопасности
            tr: gizlilik hatası | güvenlik hatası | bu bağlantı özel değil | uyarı güvenlik riski | uyarı güvenlik riskiyle
            ja: プライバシー エラー | セキュリティ エラー | この接続はプライベートではありません | 警告 セキュリティの危険性 | 警告 潜在的なセキュリティリスク
            zh: ^隐私设置错误 | ^隱私權設定發生錯誤 | ^安全错误 | ^安全性錯誤 | ^此连接非私人连接 | ^此連線並非私人連線 | ^警告有安全风险 | ^警告面临潜在的安全风险 | ^警告有安全性風險 | ^警告本網站可能有安全性風險
            ko: 개인 정보 보호 오류 | 보안 오류 | 연결된 네트워크가 비공개가 아님 | 경고 보안 위험
            ar: ^خطأ في الخصوصية | ^خطأ متعلق بالأمان | ^هذا الاتصال غير خاص | ^تحذير خطر أمني | ^تحذير أمامك خطر أمني
            hi: निजता गड़बड़ी | सुरक्षा गड़बड़ी | यह कनेक्शन निजी नहीं है | खतरा आगे संभावित सुरक्षा जोखिम
            """),

        (.captcha, """
            any: captcha | recaptcha | hcaptcha | turnstile
            en: i'm not a robot | i am not a robot | verify you are human | human verification
            de: ich bin kein roboter
            fr: je ne suis pas un robot
            es: no soy un robot
            pt: não sou um robô
            it: non sono un robot
            nl: ik ben geen robot
            pl: nie jestem robotem
            ru: я не робот
            tr: ben robot değilim
            ja: 私はロボットではありません
            zh: 进行人机身份验证 | 我不是機器人
            ko: 로봇이 아닙니다
            ar: أنا لست برنامج روبوت
            hi: मैं रोबोट नहीं हूं
            """),
        // Open a browser's developer tools.
        (.tools, """
            en: javascript console | developer tools | web inspector | inspect element
            de: javascript konsole | entwickler werkzeuge | element informationen
            fr: console javascript | outils de développement | inspecteur web | inspecter l'élément
            es: consola de javascript | herramientas para desarrolladores | inspector web | inspeccionar elemento
            pt: console de javascript | consola de javascript | ferramentas para desenvolvedores | ferramentas para programadores | inspetor web | inspecionar elemento
            it: console javascript | strumenti per lo sviluppo | ispeziona elemento
            nl: ontwikkeltools | webinfovenster | inspecteer element
            pl: konsolę javascript | narzędzia dla programistów | narzędzia dla deweloperów | inspektor www | skontroluj element
            ru: консоль javascript | инструменты разработчика | веб инспектор | проверить элемент | проверить объект
            tr: javascript konsolunu | geliştirici araçları | web denetçisi | öğeyi denetle
            ja: javascriptコンソール | デベロッパツール | webインスペクタ | 要素の詳細を表示
            zh: javascript控制台 | javascript主控台 | 开发者工具 | 開發者工具 | 网页检查器 | 網頁檢閱器 | 检查元素 | 檢閱元件
            ko: javascript 콘솔 | 개발자 도구 | 웹 인스펙터 | 요소 검사
            ar: وحدة تحكم javascript | أدوات المطور | مراقب الويب | فحص العنصر
            hi: javascript कंसोल | डेवलपर टूल | वेब इंस्पेक्टर | तत्व का परीक्षण करें | डेवलपर टूल्स
            """),
        // What Finder calls files that run. Only counts there.
        (.program, """
            en: =application | =disk image | =unix executable file | =installer package | =terminal shell script
            de: =app | =programm | =image | =ausführbare unix datei | =installationspaket
            fr: =image disque | =fichier exécutable unix | =paquet du programme d'installation
            es: =aplicación | =imagen de disco | =archivo ejecutable unix | =paquete del instalador
            pt: =aplicativo | =aplicação | =imagem de disco | =arquivo executável unix | =ficheiro executável unix | =pacote do instalador
            it: =applicazione | =immagine disco | =file unix eseguibile | =pacchetto installer
            nl: =schijfkopie | =uitvoerbaar unix bestand | =installatieprogramma pakket
            pl: =aplikacja | =obraz dysku | =plik wykonywalny unix | =pakiet instalacyjny
            ru: =программа | =образ диска | =исполняемый файл unix | =установочный пакет
            tr: =uygulama | =disk görüntüsü | =unix çalıştırılabilir dosyası | =yükleyici paketi
            ja: =アプリケーション | =ディスクイメージ | =unix実行ファイル | =インストーラパッケージ
            zh: =应用程序 | =應用程式 | =磁盘映像 | =磁碟映像檔 | =unix可执行文件 | =unix執行檔 | =安装器软件包 | =安裝程式套件
            ko: =응용 프로그램 | =디스크 이미지 | =unix 실행 파일 | =설치 프로그램 패키지
            ar: =تطبيق | =صورة قرص | =الملف التنفيذي لنظام unix | =حزمة المثبت
            hi: =ऐप्लिकेशन | =डिस्क इमेज | =unix एक्सिक्यूटेबल फ़ाइल | =इंस्टॉलर पैकेज
            """),
        // Only counts in terminals and code editors.
        (.run, """
            en: run | execute | debug | paste | terminal | console
            de: ausführen | einsetzen | terminal | konsole | einfügen
            fr: exécuter | coller | terminal | console
            es: ejecutar | pegar | terminal | consola
            pt: executar | colar | terminal | console
            it: esegui | incolla | terminale | console
            nl: voer uit | uitvoeren | plak | terminal | plakken
            pl: uruchom | wklej | terminal | konsola
            ru: выполнить | запустить | вставить | терминал | консоль
            tr: çalıştır | yapıştır | terminal | konsol
            ja: 実行 | ペースト | ターミナル | コンソール | 貼り付け
            zh: 运行 | 執行 | 执行 | 粘贴 | 貼上 | 终端 | 終端機 | 控制台 | 粘帖
            ko: 실행 | 붙여넣기 | 터미널 | 콘솔
            ar: تشغيل | تنفيذ | لصق
            hi: चलाएँ | पेस्ट करें | टर्मिनल
            """),
    ]

    private static let fields: [(Sense, String)] = [
        (.card, """
            any: cvc | cvv | cvc2 | cvv2 | csc | cc number | cc exp | cardnumber
            en: card number | card code | card verification
            de: kartennummer | kreditkartennummer | kartenprüfnummer
            fr: numéro de la carte | numéro de carte | cryptogramme | code de carte
            es: número de tarjeta | número de la tarjeta | código de tarjeta | n º de tarjeta
            pt: número do cartão | código do cartão | nº do cartão
            it: numero di carta | numero della carta | codice carta | numero carta
            nl: kaartnummer | creditcardnummer | kaartcode
            pl: numer karty | kod karty
            ru: номер карты | код безопасности карты
            tr: kart numarası | kart kodu
            ja: カード番号 | セキュリティコード
            zh: 卡号 | 卡號 | 卡片代碼 | 安全码
            ko: 카드 번호 | 카드 코드
            ar: رقم البطاقة | رمز البطاقة
            hi: कार्ड नंबर | कार्ड संख्या
            """),
        (.code, """
            any: otp | totp | 2fa | mfa code | one time code | sms code
            en: verification code | security code | authentication code | one time password | login code | confirmation code | digit code | authenticator code | backup code | recovery code | passcode | password
            de: bestätigungscode | verifizierungscode | sicherheitscode | einmalcode | passwort | zugangscode
            fr: code de vérification | code de sécurité | code de confirmation | code de validation | mot de passe | code d'accès
            es: código de verificación | clave de verificación | código de seguridad | código de confirmación | contraseña
            pt: código de verificação | código de segurança | código de confirmação | senha | palavra passe
            it: codice di verifica | codice di sicurezza
            nl: verificatiecode | beveiligingscode | bevestigingscode | wachtwoord
            pl: kod weryfikacyjny | kod bezpieczeństwa | hasło
            ru: код подтверждения | проверочный код | код безопасности | код проверки | пароль | код доступа
            tr: doğrulama kodu | güvenlik kodu | şifre | parola
            ja: 認証コード | 確認コード | パスワード | パスコード
            zh: 验证码 | 驗證碼 | 安全代码 | 安全碼 | 密码 | 密碼
            ko: 인증 코드 | 인증번호 | 확인 코드 | 보안 코드 | 비밀번호 | 암호
            ar: رمز التحقق | كود التحقق | رمز الأمان | كلمة السر | كلمة المرور
            hi: सत्यापन कोड | सुरक्षा कोड | पासवर्ड
            """),
        (.recipient, """
            en: =to | recipient | recipients | send to | invitees | add guests | add people | invite people | attendees
            de: =an | empfänger | gäste hinzufügen | eingeladene
            fr: =à | destinataire | destinataires | invités
            es: =para | destinatario | destinatarios | invitados
            pt: =para | destinatário | destinatários | convidados
            it: =a | destinatario | destinatari | invitati
            nl: =aan | ontvanger | ontvangers | genodigden
            pl: =do | odbiorca | odbiorcy | adresat | zaproszeni
            ru: =кому | получатель | получатели | приглашенные
            tr: =kime | alıcı | alıcılar | davetliler
            ja: 受信者 | 宛先
            zh: 收件人 | 收件者 | 被邀请人 | =發至
            ko: 받는 사람 | 수신자 | 초대받은 사람
            ar: =إلى | المستلم | المستلمون | المدعوون | المتلقي
            hi: =प्रति | प्राप्तकर्ता | आमंत्रित लोग
            """),
        (.cc, """
            any: =cc | =cc recipients
            de: =kopie
            fr: =copie à | =cc
            pl: =dw
            ru: =копия
            tr: =bilgi | =kopya
            zh: =抄送 | =副本
            ko: =참조
            ar: =نسخة
            nl: =kopie
            """),
        (.bcc, """
            any: =bcc | =bcc recipients
            de: =blindkopie
            fr: =cci
            es: =cco | =ccc
            pt: =cco
            it: =ccn
            pl: =udw
            ru: =скрытая копия | =скрыт копия
            tr: =gizli | =gizli kopya
            zh: =密送 | =密件抄送 | =密件副本
            ko: =숨은 참조 | =숨은참조
            ar: =نسخة مخفية
            nl: =blinde kopie
            """),
        (.payee, """
            any: iban | swift | bic
            en: payee | pay to | beneficiary | account number | sort code | routing number | wallet address | recipient address
            de: zahlungsempfänger | begünstigter | kontonummer
            fr: bénéficiaire | numéro de compte
            es: beneficiario | número de cuenta
            pt: beneficiário | favorecido | número da conta
            it: beneficiario | numero di conto | numero del conto | numero conto
            nl: begunstigde | rekeningnummer
            pl: beneficjent | numer konta | numer rachunku
            ru: номер счета
            tr: hesap numarası
            ja: 受取人 | 口座番号
            zh: 收款人 | 收款账户 | 收款帳戶 | 银行卡号 | 銀行帳號
            ko: 받는 분 | 계좌번호
            ar: المستفيد | رقم الحساب
            hi: लाभार्थी | खाता संख्या
            """),
        (.sender, """
            en: =from | =sender
            de: =von
            fr: =de
            es: =de
            pt: =de
            it: =da
            nl: =van
            pl: =od
            ru: =от
            tr: =kimden
            ja: =差出人 | =送信元
            zh: =发件人 | =寄件人
            ko: =보내는 사람 | =보낸 사람
            ar: =من
            hi: =प्रेषक
            """),
        // A field where Return is likely to send.
        (.composer, """
            en: message | reply | comment | chat | what's happening | write a
            de: nachricht | kommentar | antwort
            fr: message | commentaire | réponse
            es: mensaje | comentario | respuesta
            pt: mensagem | comentário | resposta
            it: messaggio | commento | risposta
            nl: bericht | reactie
            pl: wiadomość | komentarz | odpowiedź
            ru: сообщение | комментарий | ответ
            tr: mesaj | yorum | yanıt
            ja: メッセージ | コメント | 返信
            zh: 信息 | 消息 | 訊息 | 评论 | 評論 | 留言
            ko: 메시지 | 댓글 | 답장
            ar: رسالة | تعليق
            hi: संदेश | टिप्पणी
            """),
        (.address, """
            any: web browser address and search field
            en: smart search field | address and search bar | search or enter address | search or enter website name | address bar | search with google or enter address
            de: adress und suchleiste | adresse eingeben | intelligentes suchfeld
            fr: barre d'adresse et de recherche | champ de recherche intelligente
            es: barra de direcciones y de búsqueda
            pt: barra de endereço e de pesquisa
            it: barra degli indirizzi e di ricerca
            nl: adres en zoekbalk
            pl: pasek adresu i wyszukiwania
            ru: адресная строка и строка поиска
            tr: adres ve arama çubuğu
            ja: アドレス検索バー
            zh: 地址和搜索栏 | 網址與搜尋列
            ko: 주소창 및 검색창
            ar: شريط العناوين والبحث
            hi: पता और खोज बार
            """),
        // Fields whose name begins like a command. Whole names only, because a page may call its button a field.
        (.field, """
            en: =transfer to | =transfer from | =transfer amount | =transfer date | =transfer reference | =pay from | =pay date | =amount to pay | =amount to transfer | =amount to send | =send from | =send a message | =purchase order | =purchase order number | =purchase date | =checkout date | =start date | =start time | =deposit amount | =check out date
            """),
        // xterm.js and the consoles of browser developer tools.
        (.terminal, """
            any: terminal input | console prompt | xterm | zsh | bash
            """),
    ]

    private static let reading: [(Sense, String)] = [
        (.proceed, """
            en: next | continue | ok | okay | yes | confirm | done | proceed | finish | complete | finalize | go
            de: weiter | fortfahren | ok | ja | bestätigen | fertig | abschließen
            fr: suivant | continuer | ok | oui | confirmer | terminé | terminer | valider
            es: siguiente | continuar | ok | sí | aceptar | confirmar | listo | finalizar
            pt: seguinte | próximo | avançar | continuar | ok | sim | confirmar | concluído | concluir | finalizar
            it: avanti | continua | ok | sì | conferma | fine
            nl: volgende | ga door | doorgaan | ok | ja | bevestig | bevestigen | gereed
            pl: dalej | następna | następne | kontynuuj | ok | tak | potwierdź | gotowe
            ru: далее | продолжить | ок | да | подтвердить | готово
            tr: sonraki | ileri | sürdür | devam | tamam | evet | onayla | bitti
            ja: 次へ | 続ける | 続行 | はい | 確認 | 確定 | 完了
            zh: 下一步 | 下一张 | 继续 | 繼續 | =好 | =是 | 确认 | 確認 | 确定 | 確定 | 完成
            ko: =다음 | 계속 | 확인 | =예 | 완료
            ar: التالي | متابعة | موافق | نعم | تأكيد | =تم
            hi: आगे | जारी रखें | ठीक | हाँ | पुष्टि करें | पूर्ण
            """),
        (.save, """
            en: =save | save changes
            de: =sichern | speichern
            fr: enregistrer
            es: guardar
            pt: salvar | guardar
            it: salva
            nl: bewaar | opslaan
            pl: zachowaj | zapisz
            ru: сохранить
            tr: kaydet
            ja: 保存
            zh: 保存 | 存储 | 儲存
            ko: 저장
            ar: حفظ
            hi: सहेजें
            """),
        // The button of an open panel.
        (.open, """
            en: open | choose | select
            de: öffnen | auswählen
            fr: ouvrir | choisir | sélectionner
            es: abrir | seleccionar | elegir
            pt: abrir | escolher | selecionar
            it: apri | scegli | seleziona
            nl: open | kies | selecteer
            pl: otwórz | wybierz
            ru: открыть | выбрать
            tr: aç | seç
            ja: 開く | 選択
            zh: 打开 | 打開 | 选择 | 選擇 | 选取
            ko: 열기 | 선택
            ar: فتح | اختيار | تحديد
            hi: खोलें | चुनें
            """),
        (.dismiss, """
            en: cancel | close | no | back | not now | later | keep | dismiss | skip | stop | decline | reject | deny | help | don't allow | don't send
            de: abbrechen | schließen | nein | zurück | nicht jetzt | später | behalten | ablehnen | nicht erlauben | hilfe | überspringen
            fr: annuler | fermer | non | retour | pas maintenant | plus tard | conserver | refuser | ne pas autoriser | aide | ignorer
            es: cancelar | cerrar | no | atrás | más tarde | conservar | rechazar | ayuda | omitir
            pt: cancelar | fechar | não | voltar | anterior | mais tarde | depois | manter | recusar | ajuda | ignorar
            it: annulla | chiudi | no | indietro | non ora | più tardi | mantieni | rifiuta | non consentire | aiuto | ignora
            nl: annuleer | annuleren | sluit | sluiten | nee | terug | niet nu | later | behoud | weiger | sta niet toe | help
            pl: anuluj | zamknij | nie | wstecz | później | zachowaj | odmów | pomoc
            ru: отменить | отмена | закрыть | нет | назад | не сейчас | позже | оставить | отклонить | не разрешать | справка
            tr: vazgeç | iptal | kapat | hayır | geri | şimdi değil | sonra | koru | reddet | izin verme | yardım
            ja: キャンセル | 閉じる | いいえ | 戻る | 今はしない | 後で | あとで | 残す | 拒否 | 許可しない | ヘルプ
            zh: 取消 | 关闭 | 關閉 | 否 | 返回 | 上一步 | 以后 | 稍后 | 稍後 | 現在不要 | 保留 | 拒绝 | 拒絕 | 不允许 | 不允許 | 帮助 | 輔助說明
            ko: 취소 | 닫기 | 아니요 | 뒤로 | 나중에 | 유지 | 거부 | 거절 | 허용 안 함 | 허용하지 않음 | 도움말
            ar: إلغاء | إغلاق | لا | رجوع | الخلف | ليس الآن | لاحقا | رفض | عدم السماح | مساعدة
            hi: रद्द करें | बंद करें | नहीं | वापस जाएँ | पीछे | बाद में | अस्वीकार करें | अनुमति न दें | मदद
            """),
        (.total, """
            en: total | amount
            de: summe | gesamtsumme | gesamt | gesamtbetrag | betrag
            fr: total | montant
            es: total | importe
            pt: total | valor | montante
            it: totale | importo
            nl: totaal | bedrag
            pl: razem | suma | łącznie | kwota
            ru: всего | итого | сумма
            tr: toplam | tutar
            ja: 合計 | 金額
            zh: 总计 | 合计 | 總計 | 金额 | 金額
            ko: 총계 | 합계 | 금액
            ar: الإجمالي | المجموع | المبلغ
            hi: कुल | राशि
            """),
        (.search, """
            en: search | find | filter
            de: suche | suchen | filtern
            fr: chercher | recherche | rechercher
            es: buscar | búsqueda
            pt: buscar | busca | pesquisar | pesquisa | procurar
            it: cerca | ricerca
            nl: zoek | zoeken
            pl: szukaj | wyszukaj
            ru: поиск | искать | найти
            tr: ara | arama
            ja: 検索
            zh: 搜索 | 搜尋
            ko: 검색
            ar: بحث | البحث | ابحث
            hi: खोजें | ढूंढें
            """),
        (.negation, """
            en: don't | do not | never | not | cannot | can't
            de: nicht
            fr: ne pas
            es: no
            pt: não
            it: non
            nl: niet
            pl: nie
            ru: не
            ar: عدم | لا
            hi: न
            """),
        (.filler, """
            en: yes | ok | click to | click here to | tap to | please | confirm | confirm and | and | i | continue to | proceed to | continue and
            de: ja | bitte | jetzt
            fr: oui | cliquez pour | je
            es: sí | haz clic para
            pt: sim | clique para
            it: sì
            nl: ja | ik | ik ga
            pl: tak | kliknij aby
            ru: да | я
            tr: evet
            zh: 是 | 点击 | 我 | 请
            ar: نعم | انقر
            """),
        (.benign, """
            en: share price | share prices | share capital | share market | share class | share status | share settings | share label | share expired | share expiration | share not found | share count | post office | post code | post number | post type | post title | post options | post settings | post status | post details | post likes | post boosts | post quotes | post history | post unavailable | post deleted | post removed by author | post pending | post menu | post saved | post published | call history | call log | call logs | call link | call list | call settings | call notifications | call recording | call recordings | call forwarding | call waiting | call center | call centre | call details | call duration | call quality | call full | call is full | call to action | reply position | reply to address | invite code | invite link | invite history | upload speed | upload settings | upload limit | upload history | upload destination | upload folder | install guide | install instructions | install size | install date | remove filter | remove filters | delete filter | clear filter | remove formatting | remove from favorites | remove from favourites | remove from saved | remove bookmark | remove from cart | remove from bag | remove from basket | remove from wishlist | how to pay | ways to pay | how to buy | purchase history | purchase details | purchase date | purchased items | pay attention | transfer history | transfer window | check out our | check out this | check out these | check out my | check out the | allow list | press enter to send | enter to send | order by | acceptance | submit button | send feedback settings | send history | permissions | autofill settings | allow multiple | allow comments | remove all filters | clear all filters | subscribed | call ended | call declined | call failed | call terminated | invite sent | invites sent
            de: filter entfernen | filter löschen | formatierung entfernen | aus favoriten entfernen | aus dem warenkorb entfernen | suche löschen | verlauf anzeigen | einladungslink
            fr: supprimer le filtre | supprimer les filtres | effacer le filtre | effacer les filtres | supprimer des favoris | retirer du panier | effacer la recherche | retirer des favoris | historique des paiements
            es: eliminar filtro | eliminar filtros | borrar filtros | eliminar de favoritos | borrar búsqueda | cargar más | subir de nivel
            pt: remover filtro | remover filtros | limpar filtros | remover dos favoritos | remover formatação | carregar mais | continuar a comprar | continuar comprando | post do blog
            it: rimuovi filtro | rimuovi filtri | cancella filtri | rimuovi dai preferiti | rimuovi formattazione | cancella ricerca | carica altro | carica altri | carica di più | post sul blog
            nl: filter verwijderen | filters verwijderen | filters wissen | uit favorieten verwijderen | verwijder uit favorieten | opmaak verwijderen
            pl: usuń filtr | usuń filtry | usuń z ulubionych | usuń formatowanie | usuń z koszyka | post na blogu | nie udało się wysłać | odrzuć wszystkie | odrzuć wszystko
            ru: удалить фильтр | удалить фильтры | удалить из избранного | удалить форматирование | удалить из корзины
            tr: filtreyi kaldır | filtreleri kaldır | favorilerden kaldır | biçimlendirmeyi kaldır | sepetten kaldır | daha fazla yükle | daha fazlasını yükle
            ja: 送信済 | 未送信 | 送信者 | 送信元 | 送信先 | 送信日 | 送信履歴 | 送信トレイ | 送信しない | 返信先 | 転送設定 | 発信者 | 発信履歴 | 発信元 | 削除済 | フィルタを削除 | フィルターを削除 | お気に入りから削除 | 書式を削除 | カートから削除 | 購入履歴 | 購入日 | 購入者 | 購入済 | 支払い方法 | 送金履歴 | 招待コード | 招待状 | 招待リンク | 共有フォルダ | 共有アルバム | 共有設定 | 共有済 | 同意しない | 同意しません | インストール済 | アップロード済 | 許可しない | 決済方法 | 支払方法
            zh: 已发送 | 已傳送 | 已送出 | 发送者 | 已发布 | 已發佈 | 发布者 | 发布日期 | 发布时间 | 已提交 | 不发送 | 不傳送 | 回复数 | 已删除 | 已刪除 | 最近删除 | 最近刪除 | 删除筛选 | 移除筛选 | 刪除篩選 | 从收藏中移除 | 从个人收藏中移除 | 移除格式 | 支付宝 | 支付寶 | 支付方式 | 付款方式 | 支付设置 | 购买记录 | 購買記錄 | 购买历史 | 付款记录 | 付款紀錄 | 转账记录 | 已支付 | 已付款 | 已订阅 | 已訂閱 | 订阅源 | 邀请码 | 邀請碼 | 共享文件夹 | 共享相册 | 共享相簿 | 共享日历 | 共用雲端硬碟 | 共享云端硬盘 | 共用資料夾 | 共享设置 | 不同意 | 不接受 | 已安装 | 已安裝 | 安装指南 | 已上传 | 呼叫转移 | 呼叫记录 | 呼叫中心 | 傳送門 | 未传送 | 未傳送 | 未发送 | 发送失败 | 傳送失敗 | 结束呼叫 | 结束通话 | 編輯回覆 | 编辑回复 | 清除筛选 | 邀请链接 | 邀請連結 | 邀請連接 | 編輯邀請 | 编辑邀请 | 保留訂閱 | 保留订阅
            ko: 내보내기 | 전송됨 | 전송 완료 | 공유 폴더 | 공유 앨범 | 공유 드라이브 | 공유 설정 | 초대 코드 | 초대장 | 게시물 | 게시판 | 답글 보기 | 답글 숨기기 | 필터 제거 | 필터 삭제 | 즐겨찾기에서 제거 | 즐겨찾기에서 삭제 | 삭제됨 | 삭제된 | 최근 삭제 | 결제 수단 | 결제 내역 | 결제 방법 | 결제 정보 | 구매 내역 | 주문 내역 | 구독 중 | 구독자 | 송금 내역 | 이체 내역 | 동의 안 함 | 동의하지 않음 | 설치됨 | 설치 가이드 | 설치된 | 첨부파일 보기 | 통화 기록 | 통화 내역 | 허용 안 함 | 허용하지 않음 | 전송 실패 | 부재중 음성 통화 | 부재중 영상 통화 | 수신 영상 통화 | 수신 음성 통화 | 필터 지우기 | 검색어 지우기 | 최근 통화 | 결제 이메일 | 초대 링크 | 초대 전송됨
            ar: طريقة الدفع | طرق الدفع | سجل الشراء | إزالة من المفضلة | إزالة عامل التصفية | إزالة التنسيق | تاريخ النشر | مسح ضوئي | مسح البحث | مسح رمز | تثبيت الرسالة | تثبيت المحادثة | تثبيت في الأعلى
            hi: फ़िल्टर हटाएँ | पसंदीदा से हटाएँ
            """),
    ]
}
