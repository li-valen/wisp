/// Sending, paying and deleting for good in Italian, Portuguese, Dutch, Japanese, Korean, Russian, Polish and Turkish, in this order.
extension RiskWords {
    static let morePay = texts([
        "paga", "pagare", "acquista", "acquistare", "compra ora", "ordina ora", "effettua ordine", "conferma ordine", "invia ordine", "dona ora",
        "invia denaro", "trasferisci denaro",
        "fazer pedido", "finalizar pedido", "enviar pedido", "confirmar pagamento", "doar", "enviar dinheiro", "transferir dinheiro",
        "betalen", "betaal", "kopen", "koop nu", "bestelling plaatsen", "doneren", "geld overmaken",
        "購入", "支払", "決済", "注文を確定", "注文する", "寄付", "送金",
        "결제", "결제하기", "구매", "구매하기", "구입하기", "주문하기", "기부하기", "송금", "송금하기",
        "оплатить", "купить", "заказать", "оформить заказ", "пожертвовать", "отправить деньги", "перевести деньги",
        "zapłać", "kup", "złóż zamówienie", "zamawiam", "przekaż darowiznę", "wyślij pieniądze",
        "öde", "ödeme yap", "satın al", "sipariş ver", "bağış yap", "para gönder",
    ])

    static let moreSend = texts([
        "invia", "inviare", "pubblica", "pubblicare", "condividi ora",
        "compartilhar agora",
        "verzenden", "verzend", "versturen", "verstuur", "publiceren", "nu delen",
        "送信", "投稿する", "ポストする", "公開する", "ツイートする",
        "보내기", "전송", "전송하기", "게시", "게시하기",
        "отправить", "послать", "опубликовать",
        "wyślij", "opublikuj", "udostępnij teraz",
        "gönder", "yayınla", "hemen paylaş",
    ])

    static let moreEraseForGood = texts([
        "svuota cestino", "esvaziar lixeira", "prullenmand legen", "ゴミ箱を空にする", "すぐに削除", "휴지통 비우기", "очистить корзину", "opróżnij kosz",
        "çöp sepetini boşalt",
    ])

    static let moreDelete = texts([
        "elimina", "eliminare", "cancella", "rimuovi", "excluir", "apagar", "verwijderen", "verwijder", "wissen", "削除", "消去", "삭제", "삭제하기", "제거",
        "удалить", "стереть", "usuń", "skasuj", "sil", "kaldır",
    ])

    static let moreForGood = texts([
        "definitivamente", "per sempre", "subito", "immediatamente", "para sempre", "imediatamente", "definitief", "voorgoed", "onmiddellijk",
        "完全に", "영구", "영구히", "영구적으로", "완전히", "즉시", "навсегда", "окончательно", "безвозвратно", "немедленно", "trwale", "na zawsze",
        "natychmiast", "kalıcı", "sonsuza dek", "hemen",
    ])

    static let moreCannotUndo = texts([
        "non può essere annullata", "non può essere annullato", "não pode ser desfeita", "não pode ser desfeito", "kan niet ongedaan",
        "元に戻せません", "取り消せません", "元に戻すことはできません", "되돌릴 수 없습니다", "취소할 수 없습니다", "нельзя отменить", "невозможно отменить", "nie można cofnąć",
        "geri alınamaz",
    ])

    static let moreHarmless = texts([
        "購入履歴", "購入した", "購入済", "注文履歴", "支払い方法", "支払方法", "送信済", "구매 내역", "결제 수단", "결제 내역",
    ])
}
