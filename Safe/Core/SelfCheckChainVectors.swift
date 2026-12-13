#if DEBUG
// Requests and what Safe for Android makes of them (FC-AJDK TxHandler and
// EthTx, key 0x11…11): the unsigned TX, its fee and the signed TX, or the
// reason it is refused. Written by a scratch test in the Android repo
// from its BchTxTest, BtcTxTest, DogeTxTest and EthTxTest cases, whose
// signed bytes are MyCoins' own. The iOS port must give the same bytes.
enum ChainVectors {
    static let json = #"""
[
 {
  "name": "bch-mycoins",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"changeTo\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"feeRate\":1.0E-5}",
  "fee": 360,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff02c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388acc8730000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000",
  "signed": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000064417a733253a5463df6d7c9f63b2d61c7952ed6239e8cbe3fbe0c00a3884bbf51d124b34c24981acaf4acd31c4e63e1fa791f7499bf5a2c635b26940da0bb65f3bc4121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab8967452301000000006441cba53e89cfab442187a24eecb5931f6d6b26afec056de0f9540b23f10d7354f327b1deac65c67a7e620022a5b8c8e9067136bb4f2e6b7faad8a46fb68a0a82404121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff02c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388acc8730000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000"
 },
 {
  "name": "bch-opreturn-p2sh",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"},{\"value\":10000,\"owner\":\"bitcoincash:ppm2qsznhks23z7629mms6s4cwef74vcwvn0h829pq\"}],\"feeRate\":1.0E-5,\"opReturn\":\"hello safe 你好\"}",
  "fee": 420,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff04c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388ac102700000000000017a91476a04053bda0a88bda5177b86a15c3b29f559873877c4c0000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac0000000000000000136a1168656c6c6f207361666520e4bda0e5a5bd00000000",
  "signed": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa010000006441d622900c8d591d0e9b7d246287f54b7414794385a542abe9f637d5d23bc75af44b6e671e6c9a141a3ccfc4de2a186be124e551b7fd743b18ecbc6a557186a5c64121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab8967452301000000006441d69b329a09d74cf5a05135479938fcff37ace02b5fdb75d1527c5ec888f657cf401e17a8ee5bb2ec82cc27490b6f38ed1a839ef05888a766badb4424d457a28c4121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff04c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388ac102700000000000017a91476a04053bda0a88bda5177b86a15c3b29f559873877c4c0000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac0000000000000000136a1168656c6c6f207361666520e4bda0e5a5bd00000000"
 },
 {
  "name": "bch-no-change",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":149600,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":1.0E-5}",
  "fee": 326,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff0160480200000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388ac00000000",
  "signed": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa01000000644123872af9bb6888548f0394b5234f4d6d39a6decff4aa26e23b63cc870789de55f6f4572f88cf103f76e3e39a74eedfbca40ad41a4c9adef399bece75a425a8ce4121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab896745230100000000644156b8d715c39b8466df9607ea35e22ee7879ede5dd0fadb587148d903e7f0b72d48cc1d56d45e96faa6b7363edfc9453e144216afbeeb62ba4ff9e788b59305ff4121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff0160480200000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388ac00000000"
 },
 {
  "name": "bch-feerate3-nochangeto",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":3.0E-5}",
  "fee": 1080,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff02c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388acf8700000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000",
  "signed": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000064410017168f555dd644376fd5ac1b331c6e12cca05ea54f86d0a925f1a5198d3534f4a177ae3579526ce33f7dd8ce4998f6855938fdbf9c88dbd7cfeb13446f25844121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000064418ab3346ffdf85779ef1e377fe6b610f5f927b6049df1ef1e052ac53b518ac8cade981f8db3044b9a83759ab7786ea85ba60c828e6f5895345d724b7990a996a94121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff02c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388acf8700000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000"
 },
 {
  "name": "bch-legacy-output",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"}],\"feeRate\":1.0E-5}",
  "problem": "BAD_OUTPUT_ADDRESS"
 },
 {
  "name": "bch-dust-output",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":500,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":1.0E-5}",
  "problem": "DUST_OUTPUT"
 },
 {
  "name": "bch-not-enough",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":150000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":1.0E-5}",
  "problem": "NOT_ENOUGH"
 },
 {
  "name": "bch-fee-too-high",
  "json": "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":0.001}",
  "problem": "FEE_TOO_HIGH"
 },
 {
  "name": "btc-mycoins",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5}",
  "fee": 275,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff0460ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb872d9b000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef00000000",
  "signed": "02000000000102aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff0460ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb872d9b000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef02473044022046fde6ecf10307ad8a46e23d3e3d7dac3b1568a722e4c4b73932aa1ac0a29d1c022022ca0b62e78c34a7002fe8f4735cfb708940c911f35816177dca8d7f44e519770121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aa0247304402204379bae82d9ed1cf26f2c91c0a05e0ff0f77046720094cd8cd353023801322ea02200f7e7f1073dc47ebdfd252c4a85cfaab5b748c7400b895139033c4c8dddd681a0121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aa00000000"
 },
 {
  "name": "btc-mixed",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"db43c10bfd7db2f6b192ee801a5e525abf169e7543bfa50ef501e1a66e390a68\",\"birthIndex\":0,\"value\":50000,\"owner\":\"1Q1pE5vPGEEMqRcVRMbtBK842Y6Pzo6nK9\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5,\"prevTxs\":{\"db43c10bfd7db2f6b192ee801a5e525abf169e7543bfa50ef501e1a66e390a68\":\"0200000001cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc0300000000ffffffff0150c30000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\"}}",
  "fee": 355,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffff680a396ea6e101f50ea5bf43759e16bf5a525e1a80ee92b1f6b27dfd0bc143db0000000000ffffffff0460ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb87dd9a000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef00000000",
  "signed": "02000000000102aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffff680a396ea6e101f50ea5bf43759e16bf5a525e1a80ee92b1f6b27dfd0bc143db000000006b4830450221008f1d39440de4b2764c9c951a193cb48dac796b7c1cf527a866637353ea8e2d940220758653e41eeb579f57c497bf4155c9c5c62327d387f08b636fc67996a2e9910f0121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff0460ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb87dd9a000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef02473044022047f94167d2db486b93beb46dd8aea056ef05183cbd2823be8801776ba942b3ea0220111682d0b6f46cd97aa47b5873b130ebb3cad26b6cc54d4be65a709a5526f1f10121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aa0000000000"
 },
 {
  "name": "btc-feerate7-p2wsh",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"},{\"value\":5000,\"owner\":\"bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3\"}],\"feeRate\":7.0E-5}",
  "fee": 2226,
  "unsigned": "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff0560ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb8788130000000000002200201863143c14c5166804bd19203356da136c985678cd4d27a1b8c63296049032620680000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef00000000",
  "signed": "02000000000102aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000000ffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab89674523010000000000ffffffff0560ea000000000000160014751e76e8199196d454941c45d1b3a323f1433bd6204e0000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac307500000000000017a914b472a266d0bd89c13706a4132ccfb16f7c3b9fcb8788130000000000002200201863143c14c5166804bd19203356da136c985678cd4d27a1b8c63296049032620680000000000000160014fc7250a211deddc70ee5a2738de5f07817351cef02483045022100a6c7e22268b0913a52922820a884a3f5b0fc3a4206b7f10ac8d929994ba02b1d022024f8e84937774bdf19a89069ee440387b8f0e5e5affb14b43ad0208797577d940121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aa02473044022011c67b0f044bcd22b2a1e2bb1c9b4d1773cbf9f6edc8c7b0b8a1495570e4e77e022006122a12890afe79892c9535142b0bce9025f178a9ca1ea255ca2a7cb9e5e4050121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aa00000000"
 },
 {
  "name": "btc-taproot-output",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1p5d7rjq7g6rdk2yhzks9smlaqtedr4dekq08ge8ztwac72sfr9rusxg3297\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5}",
  "problem": "BAD_OUTPUT_ADDRESS"
 },
 {
  "name": "btc-fee-too-high",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":0.003}",
  "problem": "FEE_TOO_HIGH"
 },
 {
  "name": "btc-prev-missing",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"db43c10bfd7db2f6b192ee801a5e525abf169e7543bfa50ef501e1a66e390a68\",\"birthIndex\":0,\"value\":50000,\"owner\":\"1Q1pE5vPGEEMqRcVRMbtBK842Y6Pzo6nK9\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5}",
  "problem": "PREV_TX_MISSING"
 },
 {
  "name": "btc-prev-mismatch",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"db43c10bfd7db2f6b192ee801a5e525abf169e7543bfa50ef501e1a66e390a68\",\"birthIndex\":0,\"value\":50000,\"owner\":\"1Q1pE5vPGEEMqRcVRMbtBK842Y6Pzo6nK9\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5,\"prevTxs\":{\"db43c10bfd7db2f6b192ee801a5e525abf169e7543bfa50ef501e1a66e390a68\":\"0200000001dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd0000000000ffffffff0150c30000000000001976a91477bff20c60e522dfaa3350c39b030a5d004e839a88ac00000000\"}}",
  "problem": "PREV_TX_MISMATCH"
 },
 {
  "name": "btc-opreturn",
  "json": "{\"ver\":\"2\",\"chain\":\"BTC\",\"sender\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bc1ql3e9pgs3mmwuwrh95fecme0s0qtn2880lsvsd5\"}],\"outputs\":[{\"value\":60000,\"owner\":\"bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4\"},{\"value\":20000,\"owner\":\"1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2\"},{\"value\":30000,\"owner\":\"3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy\"}],\"feeRate\":1.0E-5,\"opReturn\":\"x\"}",
  "problem": "SCRIPT_OUTPUT"
 },
 {
  "name": "doge-mycoins",
  "json": "{\"ver\":\"2\",\"chain\":\"DOGE\",\"sender\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"inputs\":[{\"birthTxId\":\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\",\"birthIndex\":1,\"value\":3000000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"},{\"birthTxId\":\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\",\"birthIndex\":0,\"value\":2500000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"}],\"outputs\":[{\"value\":4000000000,\"owner\":\"DCiLe5VAcdLpGXURTDsaoryMWdMVBP9NoN\"}],\"changeTo\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"feeRate\":0.01,\"prevTxs\":{\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\":\"0200000001aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0000000000ffffffff0200e1f505000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac005ed0b2000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\",\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\":\"0200000001bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb0000000000ffffffff0100f90295000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\"}}",
  "fee": 374000,
  "unsigned": "02000000028381424187bacf88163e9743b680f371dc9711661bd6e2d899062c293edda3750100000000ffffffff969bc08af178cc688620539f851f6e9a7525d37c36a78ce9b56a63f45053eed10000000000ffffffff0200286bee000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac107a6259000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000",
  "signed": "02000000028381424187bacf88163e9743b680f371dc9711661bd6e2d899062c293edda375010000006b483045022100ea396da04ba67075158b60a9deb3352433b9a5a86e0661ad0543b06a32e38a4702201dbdec66a7bba7b107a9c2622c846c97917547d5055c178c9d0a9a2f385e943d0121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff969bc08af178cc688620539f851f6e9a7525d37c36a78ce9b56a63f45053eed1000000006a47304402202fdeaf8801288c6e19ac08bb24febe5264481ae47fd0102ec1569289ab0e436a02207cc7a6ffa3951aec797098ca9eff78a15c3de8070ae8dc20bec61ac2d04a9af50121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff0200286bee000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac107a6259000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000"
 },
 {
  "name": "doge-no-change",
  "json": "{\"ver\":\"2\",\"chain\":\"DOGE\",\"sender\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"inputs\":[{\"birthTxId\":\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\",\"birthIndex\":1,\"value\":3000000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"},{\"birthTxId\":\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\",\"birthIndex\":0,\"value\":2500000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"}],\"outputs\":[{\"value\":5496000000,\"owner\":\"DCiLe5VAcdLpGXURTDsaoryMWdMVBP9NoN\"}],\"changeTo\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"feeRate\":0.01,\"prevTxs\":{\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\":\"0200000001aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0000000000ffffffff0200e1f505000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac005ed0b2000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\",\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\":\"0200000001bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb0000000000ffffffff0100f90295000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\"}}",
  "fee": 374000,
  "unsigned": "02000000028381424187bacf88163e9743b680f371dc9711661bd6e2d899062c293edda3750100000000ffffffff969bc08af178cc688620539f851f6e9a7525d37c36a78ce9b56a63f45053eed10000000000ffffffff02004e9647010000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac10543700000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000",
  "signed": "02000000028381424187bacf88163e9743b680f371dc9711661bd6e2d899062c293edda375010000006a473044022040778d124409f87a1f9618e8392fc1860fd5473cc01320f41798cbf395bf7bd902207d7ceb41735c8bc816ab1938c2570a9daa45213bacd690c1673c4282825370960121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff969bc08af178cc688620539f851f6e9a7525d37c36a78ce9b56a63f45053eed1000000006b483045022100e72af8e6a487e2ef41aa7fa2013eb24852736baa712cffc5234aebfa5ea19c41022034dbcded91df77960fb81230618ef5d02a3c73d768b78f859e7fd095eff4c0b30121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff02004e9647010000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac10543700000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000"
 },
 {
  "name": "doge-prev-mismatch",
  "json": "{\"ver\":\"2\",\"chain\":\"DOGE\",\"sender\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"inputs\":[{\"birthTxId\":\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\",\"birthIndex\":1,\"value\":3000000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"},{\"birthTxId\":\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\",\"birthIndex\":0,\"value\":2500000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"}],\"outputs\":[{\"value\":4000000000,\"owner\":\"DCiLe5VAcdLpGXURTDsaoryMWdMVBP9NoN\"}],\"changeTo\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"feeRate\":0.01,\"prevTxs\":{\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\":\"0200000001aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0000000000ffffffff0200e1f505000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac005ed0b2000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\",\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\":\"0200000001aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0000000000ffffffff0200e1f505000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac005ed0b2000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\"}}",
  "problem": "PREV_TX_MISMATCH"
 },
 {
  "name": "doge-fee-too-low",
  "json": "{\"ver\":\"2\",\"chain\":\"DOGE\",\"sender\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"inputs\":[{\"birthTxId\":\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\",\"birthIndex\":1,\"value\":3000000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"},{\"birthTxId\":\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\",\"birthIndex\":0,\"value\":2500000000,\"owner\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\"}],\"outputs\":[{\"value\":4000000000,\"owner\":\"DCiLe5VAcdLpGXURTDsaoryMWdMVBP9NoN\"}],\"changeTo\":\"DU9umLs2Ze8eNRo69wbSj5HeufphJawFPh\",\"feeRate\":0.005,\"prevTxs\":{\"75a3dd3e292c0699d8e2d61b661197dc71f380b643973e1688cfba8741428183\":\"0200000001aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0000000000ffffffff0200e1f505000000001976a914531260aa2a199e228c537dfa42c82bea2c7c1f4d88ac005ed0b2000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\",\"d1ee5350f4636ab5e98ca7367cd325759a6e1f859f53208668cc78f18ac09b96\":\"0200000001bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb0000000000ffffffff0100f90295000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000\"}}",
  "problem": "FEE_TOO_LOW"
 },
 {
  "name": "unknown-chain",
  "json": "{\"ver\":\"2\",\"chain\":\"LTC\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"feeRate\":1.0E-5}",
  "problem": "UNKNOWN_CHAIN"
 },
 {
  "name": "eth",
  "unsignedTx": "02ef01078459682f008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed872bb2c8eabcc00080c0",
  "signed": "02f87201078459682f008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed872bb2c8eabcc00080c080a050992aab431d0bd35563d2af032fee9e0bedab5b427e1640cef80310b3f833c6a038ee8195070c4f5c873737598d6667ffb10065fd020aab793c2231101ea4b5d9",
  "amountText": "0.0123 ETH",
  "maxFee": "0.00084",
  "txHash": "0x69ee37663e64bebd816e7c42a3f7d6a2239fe1d6036f847727a0e55c6aa6c83e"
 },
 {
  "name": "usdt",
  "unsignedTx": "02f86d01088459682f008509502f900082fde894dac17f958d2ee523a2206206994597c13d831ec780b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed0000000000000000000000000000000000000000000000000000000000bc4b20c0",
  "signed": "02f8b001088459682f008509502f900082fde894dac17f958d2ee523a2206206994597c13d831ec780b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed0000000000000000000000000000000000000000000000000000000000bc4b20c001a09f59f2ff84da8ee24a823295de7c4ff86b553f0ee62129d29b87847eba1f5b49a028736b0747934c21100caa5fa5c43e637842362a9746c399f216eca8fb4c990d",
  "amountText": "12.34 USDT",
  "maxFee": "0.0026",
  "txHash": "0xca788c4925d1abef9f6db5d6a185e89c98385ce2a148508fa8ea31f3c6188dc1"
 },
 {
  "name": "usdc",
  "unsignedTx": "02f86d01088459682f008509502f900082fde894a0b86991c6218b36c1d19d4a2e9eb0ce3606eb4880b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed00000000000000000000000000000000000000000000000000000000075bcd15c0",
  "signed": "02f8b001088459682f008509502f900082fde894a0b86991c6218b36c1d19d4a2e9eb0ce3606eb4880b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed00000000000000000000000000000000000000000000000000000000075bcd15c080a03b10d184b9e58d1abd02977e847c3b669961aa17dd876a4929dcd25db48420cda005a443ec8da751997ace5c5269f5a72dc428344a01f728eb3e2943a587311d03",
  "amountText": "123.456789 USDC",
  "maxFee": "0.0026",
  "txHash": "0xd3a6a7faaa51696531db093500b30c2520412aead47cab7e7823cbd42938583f"
 },
 {
  "name": "approve",
  "unsignedTx": "02f86d01088459682f008509502f900082fde894dac17f958d2ee523a2206206994597c13d831ec780b844095ea7b30000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed000000000000000000000000000000000000000000000000000000000000000ac0",
  "problem": "UNKNOWN_CALL"
 },
 {
  "name": "eth-fee-too-high",
  "unsignedTx": "02e901078459682f008602ba7def3000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed0180c0",
  "problem": "FEE_TOO_HIGH"
 },
 {
  "name": "eth-gas-low",
  "unsignedTx": "02e801078459682f008509502f9000824e20945aaeb6053f3e94c9b9a09f33669435e7ef1beaed0180c0",
  "problem": "GAS_LIMIT"
 },
 {
  "name": "eth-zero",
  "unsignedTx": "02e801078459682f008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed8080c0",
  "problem": "ZERO_AMOUNT"
 },
 {
  "name": "eth-chain5",
  "unsignedTx": "02e80507843b9aca008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed0180c0",
  "problem": "WRONG_CHAIN"
 },
 {
  "name": "eth-big-value",
  "unsignedTx": "02f101078459682f008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed8942ed123b0bd8203a1480c0",
  "signed": "02f87401078459682f008509502f9000825208945aaeb6053f3e94c9b9a09f33669435e7ef1beaed8942ed123b0bd8203a1480c001a03d5c74ef78ddf9bb2d00896e190f94cccd59249beb69f4cbb86efd5c860fe4a6a04bd6f35cd7fab348b681bf8cd51a484f0f0d2fce152e86c28e244593b15ae234",
  "amountText": "1234.567890123456789012 ETH",
  "maxFee": "0.00084",
  "txHash": "0x22a8c039e4ff7ff1c2c75597063ce9bf7d319368ada7d7958a54b0bc76dae52d"
 },
 {
  "name": "malformed",
  "unsignedTx": "02c0",
  "problem": "MALFORMED"
 }
]
"""#
}
#endif
