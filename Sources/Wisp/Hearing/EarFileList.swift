/// Every file of a model that Wisp hears with. Written by scripts/make-ear-files.py; do not edit it by hand.
struct EarFileList {
    let repository: String
    /// Hugging Face serves a commit unchanged forever.
    let revision: String
    /// One file per line, as in `VoiceFileList`: size in bytes, SHA-256, revision, path in the repository.
    let text: String

    static let european = EarFileList(repository: "FluidInference/parakeet-ultra-coreml", revision: "95eaa59a39d4394f047a4dc5cce480388a60d1b6", text: """
    243 fe92b6cfaa012abd5248c0bc877832f19807015abffc60d87b8ccc8ccb48b3b5 r Decoder.mlmodelc/analytics/coremldata.bin
    560 3b06e66768f0df7e21795f50e2b29300e33eeb1a2579dc42c695279c2d308497 r Decoder.mlmodelc/coremldata.bin
    13110 956f600207f88396017ca5c96cfa3acd5bfee60835a5b44b762e033a8fb28955 r Decoder.mlmodelc/model.mil
    23604992 02a0d219f281b9665bc10c8768649403b2eebbbf4b44c627041d948e0de11bb4 r Decoder.mlmodelc/weights/weight.bin
    243 d87101d824d6723cf95304da33755c3c60e762663b9ef2b0c4bd0aa166a09a0d r Encoder.mlmodelc/analytics/coremldata.bin
    514 397a84a4062f563cbc5f56077c674f09a61d85be5090f61d2f1932afb92ac0fe r Encoder.mlmodelc/coremldata.bin
    1002653 f5d601568a4171d99a314c0fe3f6bc67715da2623732a3fb566e050ea83e5848 r Encoder.mlmodelc/model.mil
    594211328 315ba01f33cadbf601d43ac7f5c86208b7aa75fdaa34705c9869d5abe3521c9b r Encoder.mlmodelc/weights/weight.bin
    243 68d38ca646aebafa7a9329e2efda50f5767c49e89fdb5f77f212072bb66f97c4 r JointDecisionv3.mlmodelc/analytics/coremldata.bin
    592 5e3af5a4ce686f6c237cadbd9284e10d333bc0e1546633cd0e430e6194044bc4 r JointDecisionv3.mlmodelc/coremldata.bin
    11777 791b3c3cf3eb2079c84623fc880f6bba008d1366e5f8b03e9a8ed8bd4d7194a0 r JointDecisionv3.mlmodelc/model.mil
    12642764 3f310b85b82341c53ec383025ab094a4e462ee1c592e1ad7c6bfe39cff66ca25 r JointDecisionv3.mlmodelc/weights/weight.bin
    243 c9beeb989c8d66f8be11df59bc6df277ec76cee404f6865b46243835ef562f6d r Preprocessor.mlmodelc/analytics/coremldata.bin
    486 dbde3f2300842c1fd51ef3ff948a0bcffe65ffd2dca10707f2509f32c1d65b1d r Preprocessor.mlmodelc/coremldata.bin
    2841 2a98699e22d279dd37fa1d238aeb1c6db1df0d6fad687775324157689d8f3acf r Preprocessor.mlmodelc/metadata.json
    28181 4b8518a956450fec57f06c2a21bdffc26973f7f1fa6842fb38fe917f896b6b93 r Preprocessor.mlmodelc/model.mil
    491072 129b76e3aeafa8afa3ea76d995b964b145fe83700d579f6ff42c4c38fa0968ea r Preprocessor.mlmodelc/weights/weight.bin
    151122 7ec60e05f1b24480736ec0eed40900f4626bce1fa9a60fd700ec7e2a59198735 r parakeet_vocab.json
    """)

    static let english = EarFileList(repository: "FluidInference/parakeet-tdt-0.6b-v2-coreml", revision: "ee09c569f73759e6d44c9bd16766f477b2b36d39", text: """
    243 46de1a6fe2e49d19a2125bc91acf020df7f2aea84ba821532aade8427a440b05 r Decoder.mlmodelc/analytics/coremldata.bin
    554 d200ca07694a347f6d02a3886a062ae839831e094e443222f2e48a14945966a8 r Decoder.mlmodelc/coremldata.bin
    3427 90a279b822496316458febc0ce761ab05954fadd9d66aa97bea077a35fc8f2b2 r Decoder.mlmodelc/metadata.json
    13106 7b95a5a6b672c652000348a67b6d4d92bb8e176b978c6666fe73c28a4d7ec579 r Decoder.mlmodelc/model.mil
    14429952 27d26890221d82322c1092fd99d7b40578e435d5cf4b83c887c42603caf97aba r Decoder.mlmodelc/weights/weight.bin
    243 42e638870d73f26b332918a3496ce36793fbb413a81cbd3d16ba01328637a105 r Encoder.mlmodelc/analytics/coremldata.bin
    485 4def7aa848599ad0e17a8b9a982edcdbf33cf92e1f4b798de32e2ca0bc74b030 r Encoder.mlmodelc/coremldata.bin
    2926 58222fbc48c13c49d9715567803cd50cb9c23e4360462e0f8ffcea59a2c73c63 r Encoder.mlmodelc/metadata.json
    959769 ed7b19156ca29fa7dfd6891deb9fda4b0e8893f68597c985d135736546a43808 r Encoder.mlmodelc/model.mil
    445187200 4adc7ad44f9d05e1bffeb2b06d3bb02861a5c7602dff63a6b494aed3bf8a6c3e r Encoder.mlmodelc/weights/weight.bin
    243 f1183ba213bb94a918c8d2cad19ab045320618f97f6ca662245b3936d7b090f7 r JointDecision.mlmodelc/analytics/coremldata.bin
    534 e2c6752f1c8cf2d3f6f26ec93195c9bfa759ad59edf9f806696a138154f96f11 r JointDecision.mlmodelc/coremldata.bin
    2936 ba8d309417b9acd4a175fdb15687de6a941db2f5b06666a60e7cf3cc8e2d3c3c r JointDecision.mlmodelc/metadata.json
    9722 93bf82042235127cb81ab537dcae47a1c2e7e242ce4ffdaf772981b45eedc4f0 r JointDecision.mlmodelc/model.mil
    3453388 ca22a65903a05e64137677da608077578a8606090a598abf4875fa6199aaa19d r JointDecision.mlmodelc/weights/weight.bin
    243 03ab3c1327a054c54c07a40325db967ec574f2c91dcc8192bfa44aa561bcf2d8 r Preprocessor.mlmodelc/analytics/coremldata.bin
    494 d88ea1fc349459c9e100d6a96688c5b29a1f0d865f544be103001724b986b6d6 r Preprocessor.mlmodelc/coremldata.bin
    2974 fb16c581ff5e1b962e7cb2181ed892cd32f9f84c12b6e80ff3e089f28e35bcbb r Preprocessor.mlmodelc/metadata.json
    27166 3e06d16fd061294c8a75be68c43a3b1ed1f593d4a9c35249e9cdbccadc59721e r Preprocessor.mlmodelc/model.mil
    298880 a5f7df6c7f47147ae9486fe18cc7792f9a44d093ec3c6a11e91ef2dc363c48dc r Preprocessor.mlmodelc/weights/weight.bin
    18762 57019fe3c745772ca83a1b048a4bb951cd51329504ea33d4d83316b96e279a97 r parakeet_vocab.json
    """)
}
