/// Every file of the natural voice. Written by scripts/make-voice-files.py; do not edit it by hand.
enum VoiceFileList {
    static let repository = "FluidInference/kokoro-82m-coreml"
    /// The commits that the pinned FluidAudio version loads. Hugging Face serves a commit unchanged forever.
    static let revisions: [Substring: String] = [
        "r": release,
        "b": "006395f65025af251858b1ab0a7178a6a1e73f9f",
        "f": "89102029b6d998c48a76a613805905a9704f1055",
    ]
    static let release = "8707eee7982d47e7d8010b20af482dff78ef3ca4"

    /// One file per line: size in bytes, SHA-256, revision, path in the repository.
    static let text = """
    28532 8c832ff9daa04c638ec32e39a3edf795612a63e13ff102181e69a918a2551367 r ANE-v3/manifest.json
    87461 41e2d90554b89e9d9f5c9f278803ae5cfbd8398a42c2b1c4be0bd98f755ee6c8 r ANE-v3/decoder/KokoroDecoderPre_100.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 0b758dd755a4fab0c1f4a0a16f302d59e8bb38b2200a8bd29f21acfa61e6547c r ANE-v3/decoder/KokoroDecoderPre_100.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 45034398ef6aadd3af081e2114a90e7ac01ce6ee5260692ec85dbda7fe7465d5 r ANE-v3/decoder/KokoroDecoderPre_100.mlpackage/Manifest.json
    87461 cd1fc5ed538f7fb6f57e38dc30c71cbe498344fde764720ec41d8d9b868887ba r ANE-v3/decoder/KokoroDecoderPre_120.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 7f4ba8ddae5d4b6e73bdd19f2d79489963ab41fc1a57d1606001f3cfe5fe82dc r ANE-v3/decoder/KokoroDecoderPre_120.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 72d8e9e63859d9df75d74692dd280ffb9f5a106d12f5d25980ab85ecb7a8aefa r ANE-v3/decoder/KokoroDecoderPre_120.mlpackage/Manifest.json
    87594 063ebadde6b40a05ffc5faef75d69119c3a7e3e45773e05d45ac36b410077c9a r ANE-v3/decoder/KokoroDecoderPre_140.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 b6fc4a5e50a46c7f14606c0e7d94ded1affce76887f1c93fa44a1eac1eb09fc6 r ANE-v3/decoder/KokoroDecoderPre_140.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 044a45a90ef2a508a79594c11836959f6cc442fe5b75cfa83531593d0bfae1fd r ANE-v3/decoder/KokoroDecoderPre_140.mlpackage/Manifest.json
    87594 e45dee9912b7be925af4ebec56ebf0a9d817b9a2567d3045e7e1caebced4a992 r ANE-v3/decoder/KokoroDecoderPre_160.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 52149a34cb5952ce37f8aacf0502aa0f64fc4f92b1f7c96c7296887d3209c00a r ANE-v3/decoder/KokoroDecoderPre_160.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 4cae972e9bad11cbc22eb718f56749ccb59b31d53bb3ef62cf2fa6c9a6d2afa6 r ANE-v3/decoder/KokoroDecoderPre_160.mlpackage/Manifest.json
    87594 f9f1f91ae1c14e32e4a8e6efb187ed0a620b99daa2c8b80018ce3e8a6600a3da r ANE-v3/decoder/KokoroDecoderPre_180.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 707e95412b95e00a947b32a7feb3c76c68b90a6ac862b2f1f0003b6ab6b1e504 r ANE-v3/decoder/KokoroDecoderPre_180.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 05d9303de81c0d68272b025e21aca8ba6027bfc31631af6a6d47977329c4b88b r ANE-v3/decoder/KokoroDecoderPre_180.mlpackage/Manifest.json
    87594 1f85ffa9dce80aee4a24392b41aa41d765e39dd55748b1e0b69df6c1b9d0fa60 r ANE-v3/decoder/KokoroDecoderPre_200.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 0b758dd755a4fab0c1f4a0a16f302d59e8bb38b2200a8bd29f21acfa61e6547c r ANE-v3/decoder/KokoroDecoderPre_200.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 97d52d353b1229c955316a14e056688b1d742b27fe5736d3ff4e1fbe2189539a r ANE-v3/decoder/KokoroDecoderPre_200.mlpackage/Manifest.json
    87594 7078a0fe9a2148883364f47009dee63c773a934099c6451859f76a845cd0ab33 r ANE-v3/decoder/KokoroDecoderPre_240.mlpackage/Data/com.apple.CoreML/model.mlmodel
    33642176 707e95412b95e00a947b32a7feb3c76c68b90a6ac862b2f1f0003b6ab6b1e504 r ANE-v3/decoder/KokoroDecoderPre_240.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 1042fd25d08995fcecc28a74feb70852669f2a5edc2cbaecb07d2297218850ad r ANE-v3/decoder/KokoroDecoderPre_240.mlpackage/Manifest.json
    91074 f9c9e5941e8c23cb69a3ec670470ac3bbeb63c5876999ac2a59d4518aaf908df r ANE-v3/fast/KokoroAlbert_128.mlpackage/Data/com.apple.CoreML/model.mlmodel
    5718848 36089a39359b800d3e2c60e5e8ac9217d8f2d1010a8b9273192290e621f1fabc r ANE-v3/fast/KokoroAlbert_128.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 d3fcf7d1450866fd5bd5ce99df6f8a0358619f05896b10ddcbeee31e68d3810e r ANE-v3/fast/KokoroAlbert_128.mlpackage/Manifest.json
    90614 445dc9bcfa196da380a3b47bf602307cbec01a529b407df4ba31c34ba9980b86 r ANE-v3/fast/KokoroAlbert_32.mlpackage/Data/com.apple.CoreML/model.mlmodel
    5718848 36089a39359b800d3e2c60e5e8ac9217d8f2d1010a8b9273192290e621f1fabc r ANE-v3/fast/KokoroAlbert_32.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 7275b5a061ed9a95dfa8b182a553e0e97c64d619000899f14a8d922d75d0b9e8 r ANE-v3/fast/KokoroAlbert_32.mlpackage/Manifest.json
    90646 8dacdea951068efa8dd1370b4d8b7156fcdcef6c34f0f8d15e4d35070db8e645 r ANE-v3/fast/KokoroAlbert_64.mlpackage/Data/com.apple.CoreML/model.mlmodel
    5718848 36089a39359b800d3e2c60e5e8ac9217d8f2d1010a8b9273192290e621f1fabc r ANE-v3/fast/KokoroAlbert_64.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 3a99d60a9b318f65caa4918799e69fe7a1548f15dbf38d0cdc3c95afa6f66561 r ANE-v3/fast/KokoroAlbert_64.mlpackage/Manifest.json
    357002 e2fadc3aba5d8ff69b2473fcd69e9a4d988d4d6c7ca8c383e5902d2b68338cab r ANE-v3/fast/KokoroSourceGenerator.mlpackage/Data/com.apple.CoreML/model.mlmodel
    39353848 e4ada8b28c56a4acda6a88e7c6d076aa65a39051841597bc0c4c07a60afe5ac2 r ANE-v3/fast/KokoroSourceGenerator.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 c33fd43b96f425410f39d1b5b2fb805ddba985b543f04b6fa6b516bc96caeddb r ANE-v3/fast/KokoroSourceGenerator.mlpackage/Manifest.json
    8340 8c673a8a177056db2a91f214b40ab9033f7a3221bd1be5ef4282c6403cff0de3 r ANE-v3/fast/native-source.json
    484108 18f332f0536be4e503cc21487a9b687e1b4ba6b1294151d6559781ea12d14f54 r ANE-v3/fold/KokoroGeneratorFold_100.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44320428 74f781b1b17f4f20ec98264fb782b26c437143348da850a26e5d42da4ba9f835 r ANE-v3/fold/KokoroGeneratorFold_100.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 48181b857d0e0d12e70bd71afcaffe406384b11a7c7c52fe76c9b6633c5f8b15 r ANE-v3/fold/KokoroGeneratorFold_100.mlpackage/Manifest.json
    484108 a5c6d3121966ca1012e41fefa0850538b25ed49a9f371bc43bfd39bea85521e9 r ANE-v3/fold/KokoroGeneratorFold_120.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44320428 74f781b1b17f4f20ec98264fb782b26c437143348da850a26e5d42da4ba9f835 r ANE-v3/fold/KokoroGeneratorFold_120.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 366c98dcd2df7a1a7ccf0b718701600b8494df6f28d7176b0829d1f8a5c1e981 r ANE-v3/fold/KokoroGeneratorFold_120.mlpackage/Manifest.json
    484425 f63359dc7b45352eb2e138989c56ff78205daa09e9c66ebc4a2ac04bb9509a8c r ANE-v3/fold/KokoroGeneratorFold_140.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44322988 08066adb61066b6296949b5d32ebe288d4145fc394998c9c960c9014f218cf87 r ANE-v3/fold/KokoroGeneratorFold_140.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 347076e19faf56694e376f8f4f4e739a99baf4e4d2cdc7e0a788ea724fb4944b r ANE-v3/fold/KokoroGeneratorFold_140.mlpackage/Manifest.json
    484426 82217074fcbd1d51e82159f911ad85b397649c2d045c39cb00d923690e51d8a8 r ANE-v3/fold/KokoroGeneratorFold_160.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44322988 08066adb61066b6296949b5d32ebe288d4145fc394998c9c960c9014f218cf87 r ANE-v3/fold/KokoroGeneratorFold_160.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 8a295dfe5798a5c14749a780d26bfb2101372c792abd259e8710a19883946850 r ANE-v3/fold/KokoroGeneratorFold_160.mlpackage/Manifest.json
    484426 3c906abad5e2f53ef9d5fb96b8d350d7209b0fd36238b90f1c89ce3423d6d844 r ANE-v3/fold/KokoroGeneratorFold_180.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44322988 08066adb61066b6296949b5d32ebe288d4145fc394998c9c960c9014f218cf87 r ANE-v3/fold/KokoroGeneratorFold_180.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 94f333b366c297e8720f4c976875c647deb3c578e968994d47402d2b36aacc3a r ANE-v3/fold/KokoroGeneratorFold_180.mlpackage/Manifest.json
    484426 4604964fbb6fe03c1f70626b41e032184e7cbfc179acc737c95934f6b77b5d1a r ANE-v3/fold/KokoroGeneratorFold_200.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44322988 08066adb61066b6296949b5d32ebe288d4145fc394998c9c960c9014f218cf87 r ANE-v3/fold/KokoroGeneratorFold_200.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 6f59ac2ec659ca3f31d0486097a67808d2fb6e71a4e756f7acfaa33687a8974f r ANE-v3/fold/KokoroGeneratorFold_200.mlpackage/Manifest.json
    484426 b38ef700434ec3e13cb96f85c6c16b194148de6c5d0639b6c289c2497f901c31 r ANE-v3/fold/KokoroGeneratorFold_240.mlpackage/Data/com.apple.CoreML/model.mlmodel
    44322988 08066adb61066b6296949b5d32ebe288d4145fc394998c9c960c9014f218cf87 r ANE-v3/fold/KokoroGeneratorFold_240.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 0814ed29006fa283dbc6812b2918cbc096aacc751f6eb0725a17fb8597311e23 r ANE-v3/fold/KokoroGeneratorFold_240.mlpackage/Manifest.json
    92156 1efeed89cf916ee5fd38a7b4aef8d79a6444eef6b5521514c5ab34e7164f36a2 b ANE/KokoroAlbert.mlpackage/Data/com.apple.CoreML/model.mlmodel
    5718848 36089a39359b800d3e2c60e5e8ac9217d8f2d1010a8b9273192290e621f1fabc b ANE/KokoroAlbert.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 10df12c725ef649894bb0b6e2094348fc5571c846322889cffc59f2e255241e7 b ANE/KokoroAlbert.mlpackage/Manifest.json
    76250 894168c950938e0b776f010b4278b1aae65aa1ce3dd8bdfa4c4170ca80362d0d b ANE/KokoroNoise_v2.mlpackage/Data/com.apple.CoreML/model.mlmodel
    4580160 1102fc2d31dfcfe3de3978a4c78b65202ff8b0a4d55a9304213bd4e8bda66bc2 b ANE/KokoroNoise_v2.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 143586c48da49b399761e0b40371dba6191d6060a9a238cbbcec7ed81cc35d73 b ANE/KokoroNoise_v2.mlpackage/Manifest.json
    49183 5b1ec258a17ca6419da5c90c66e147a7c3699ea3ed620c4b0db715f6b3f5aa26 b ANE/KokoroPostAlbert.mlpackage/Data/com.apple.CoreML/model.mlmodel
    13806464 e4f300a23cc2e05d38680d9fc94681cc722d445076d1d248f83255122ba091c8 b ANE/KokoroPostAlbert.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 2d0fd3c94d21d690dbad0e96a395cd02dc8dbb4e04f4f814963173973d48ef25 b ANE/KokoroPostAlbert.mlpackage/Manifest.json
    243 804d7d2e9a8fed345cedb57da61bd27fdd95db22a070cfa7d42ccd4f8e80a443 b ANE/KokoroProsody_v2.mlmodelc/analytics/coremldata.bin
    421 db8776a4896f690fd254cdb68a4551c168411c9b3fb98219630215bc3c357986 b ANE/KokoroProsody_v2.mlmodelc/coremldata.bin
    73353 e6acad9f44d70b1dba0aea6a5d25ee4edf68fe8f2933399ee81f70ace61cbc8b b ANE/KokoroProsody_v2.mlmodelc/model.mil
    8513664 70eea4cd2523992fa1fea840e31ab6f4fdd69c1598e220985a2ae6ea5da1e944 b ANE/KokoroProsody_v2.mlmodelc/weights/weight.bin
    243 a06e4b91c2b8a8be3ff701558a5f1f6484921f948202663fe6df78f248d42222 b ANE/KokoroTail_v2.mlmodelc/analytics/coremldata.bin
    392 527271f6df56cc308a5f89374c92108aef7b837ab15f0ba4900d555588dbd905 b ANE/KokoroTail_v2.mlmodelc/coremldata.bin
    1872 7708ecc145eecf8e3ef5ef8979ea7a4f77d04c8da787454c6d9190e5300fc50b b ANE/KokoroTail_v2.mlmodelc/metadata.json
    7014 b0b8fd573bac76ba7eb85730eeb25538fc7f1c666ecbf939fd4b3a4ad4495ad7 b ANE/KokoroTail_v2.mlmodelc/model.mil
    81088 8ede31ec20df7d86a124287ac12d13507651e2a693e9d4f35f0e7f92cba422c7 b ANE/KokoroTail_v2.mlmodelc/weights/weight.bin
    255741 18481f9531abd0d01cf6fe6b8837b98263e8a63d87db56324d49ed57cc5c75fa b ANE/KokoroVocoder.mlpackage/Data/com.apple.CoreML/model.mlmodel
    48889920 6d1f96eb50218ab687b12d6d862d2ae854c12b7165c3cd9b6b5cef261ef02ff1 b ANE/KokoroVocoder.mlpackage/Data/com.apple.CoreML/weights/weight.bin
    617 83fc9c3c356e0c4022f9547519a2e0919d0e0e40727a0829d60bb69212e28855 b ANE/KokoroVocoder.mlpackage/Manifest.json
    522240 d583ccff3cdca2f7fae535cb998ac07e9fcb90f09737b9a41fa2734ec44a8f0b b ANE/af_heart.bin
    1416 8d65b0188b77eafc60751dac42bbac7ab5f5685074af44db91d1877b42dc1d7c b ANE/vocab.json
    243 adef3747bd00e98eb1835a6d4f5d3255f0e7b8a4fb2c9978fd25f23f164f489b f ANE/KokoroVocoder_v2.mlmodelc/analytics/coremldata.bin
    628 25bfff2648761222286f9030cd961a617ab877e5e46d7d609645db2496c5e447 f ANE/KokoroVocoder_v2.mlmodelc/coremldata.bin
    4416 2e7a96ceb2ed6c639117972069a6cca3bc09580de6dfad23e001cc03f2a63913 f ANE/KokoroVocoder_v2.mlmodelc/metadata.json
    277524 3553255bc5a7a5236518f1a59d5725e4c79a0189b6121af3e39716febbcc4444 f ANE/KokoroVocoder_v2.mlmodelc/model.mil
    49084224 0a923a2f471764073d584ac9eea41b74f6e92ad39a746b3222121a2aed0eb3aa f ANE/KokoroVocoder_v2.mlmodelc/weights/weight.bin
    243 cf7fbd7e7a65529b2d2bf3941e458a0ab6dff7a298bf48e205a1727c81c26a99 r G2PEncoder.mlmodelc/analytics/coremldata.bin
    398 0f14d46ca9fd06c68b4717294575b2b99449e67d40b7a2c56f926bf05cd90b11 r G2PEncoder.mlmodelc/coremldata.bin
    2034 c8e0cfd7f494ac1b3662ff8f1914b2b45f79ffb2791724cdc0576981996732e1 r G2PEncoder.mlmodelc/metadata.json
    20392 8c617e569f37286b056dad800d862dc145be9a95fa9ed43857bb646ba199d7da r G2PEncoder.mlmodelc/model.mil
    694592 6926bcd2827d21fec82839487b987e06f85fd8a6a5bb896bc4f6062461d014ec r G2PEncoder.mlmodelc/weights/weight.bin
    243 dbf1767747fdc188222d467a45b04608b396c76c71db3abb18a5fb3680ef9827 r G2PDecoder.mlmodelc/analytics/coremldata.bin
    545 607e960f19b4d9a30317a5a11869fcce84b300a909fcab2cc756c0d98e2dacd9 r G2PDecoder.mlmodelc/coremldata.bin
    3064 e54e98484fd60d26f22fd3c4e7fe87b0d92a5d2de1f958cc3c4bb36d4ae06a44 r G2PDecoder.mlmodelc/metadata.json
    19737 fe647c598e0d9454d360b8ee49a59ae57ca147fc5330863ba84ccb90dce482ad r G2PDecoder.mlmodelc/model.mil
    828030 cbaeb4e743359f607ab161af0c6d8a817462fdaec622ee788ef8ef952c5f8214 r G2PDecoder.mlmodelc/weights/weight.bin
    1665 295ed64b86c2820cd665b0602ae50c6947c0e82ac643082873e0be87dca282ce r g2p_vocab.json
    10444631 6b36ba313202227d6914ad32cd684a0304bd2757e9ec4158ea7bc36ec40e224e r us_lexicon_cache.json
    2678538 e7bdbe207b927d1e59556dcda69b976cbbdc87be5e4affeea5bf030fca80e55c b voices/af_bella.json
    2678091 7c983af1d3317de8a821ea46ab3cb8f1839624f91adb66bb5f24043a777078ba b voices/am_fenrir.json
    2667552 ec6e03f1fc30c11020ade45f587a64e1b8c51c08e8ab6f59bdf089f410c2b924 b voices/am_michael.json
    """
}
