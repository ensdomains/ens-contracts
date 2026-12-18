export const algorithms = [
  [
    'RSASHA1Algorithm',
    // This test vector generated from the zone using the following Python script:
    // import dns.rrset
    //
    // dnskey = dns.rrset.from_text("org.", 900, "IN", "DNSKEY", "256 3 7 AwEAAXxsMmN/JgpEE9Y4uFNRJm7Q9GBwmEYUCsCxuKlgBU9WrQEFRrvAeMamUBeX4SE8s3V/TEk/TgGmPPp0pMkKD7mseluK6Ard2HZ6O3nPAzL4i8py/UDRUmYNSCxwfdfjUWRmcB9H+NKWMsJoDhAkLFqg5HS7f0j4Vb99Wac24Fk7")
    //
    // soa = dns.rrset.from_text("org.", 900, "IN", "SOA", "a0.org.afilias-nst.info. noc.afilias-nst.info. 2012953483 1800 900 604800 86400")
    // buf = StringIO()
    // soa.to_wire(buf)
    //
    // rrsig = dns.rrset.from_text("www.example.net.", 900, "IN", "RRSIG", "SOA 7 1 900 20180511092623 20180420082623 1862 org. NNyzNfXm72KiOuKvkd/s57kw4bYTX0xh4QBBca36MbYOl7SoqojQOfrUQmVj6/khTAOh2Ywx/S/2CKRQEhavsdBLKT29TlD5ahyzDHQu1hwvS6ZAqXgaPqeiXJiJodEUFkeCRWpp43iuqwh55mz6EeGqpX7vUpQ3DCDgfa3lo18=")
    //
    // signature = rrsig[0].signature
    // rrsig[0].signature = ''
    // signdata = rrsig[0].to_digestable() + buf.getvalue()
    //
    // print ('0x' + dnskey[0].to_digestable().encode('hex'), '0x' + signdata.encode('hex'), signature.encode('hex'))
    [
      // org.			705	IN	DNSKEY	256 3 7 AwEAAXxsMmN/JgpEE9Y4uFNRJm7Q9GBwmEYUCsCxuKlgBU9WrQEFRrvA eMamUBeX4SE8s3V/TEk/TgGmPPp0pMkKD7mseluK6Ard2HZ6O3nPAzL4 i8py/UDRUmYNSCxwfdfjUWRmcB9H+NKWMsJoDhAkLFqg5HS7f0j4Vb99 Wac24Fk7
      '0x01000307030100017c6c32637f260a4413d638b85351266ed0f460709846140ac0b1b8a960054f56ad010546bbc078c6a6501797e1213cb3757f4c493f4e01a63cfa74a4c90a0fb9ac7a5b8ae80addd8767a3b79cf0332f88bca72fd40d152660d482c707dd7e3516466701f47f8d29632c2680e10242c5aa0e474bb7f48f855bf7d59a736e0593b',
      // org.			39	IN	SOA	a0.org.afilias-nst.info. noc.afilias-nst.info. 2012953483 1800 900 604800 86400
      '0x00060701000003845af561bf5ad9a42f0746036f726700036f72670000060001000003840043026130036f72670b6166696c6961732d6e737404696e666f00036e6f630b6166696c6961732d6e737404696e666f0077fb3b8b000007080000038400093a8000015180',
      // org.			39	IN	RRSIG	SOA 7 1 900 20180511092623 20180420082623 1862 org. NNyzNfXm72KiOuKvkd/s57kw4bYTX0xh4QBBca36MbYOl7SoqojQOfrU QmVj6/khTAOh2Ywx/S/2CKRQEhavsdBLKT29TlD5ahyzDHQu1hwvS6ZA qXgaPqeiXJiJodEUFkeCRWpp43iuqwh55mz6EeGqpX7vUpQ3DCDgfa3l o18=
      '0x34dcb335f5e6ef62a23ae2af91dfece7b930e1b6135f4c61e1004171adfa31b60e97b4a8aa88d039fad4426563ebf9214c03a1d98c31fd2ff608a4501216afb1d04b293dbd4e50f96a1cb30c742ed61c2f4ba640a9781a3ea7a25c9889a1d114164782456a69e378aeab0879e66cfa11e1aaa57eef5294370c20e07dade5a35f',
    ],
  ],
  [
    'RSASHA256Algorithm',
    // This test vector generated from the example in RFC5702 using the following Python script:
    // import dns.rrset
    //
    // dnskey = dns.rrset.from_text("example.net.", 3600, "IN", "DNSKEY", "256 3 8 AwEAAcFcGsaxxdgiuuGmCkVImy4h99CqT7jwY3pexPGcnUFtR2Fh36BponcwtkZ4cAgtvd4Qs8PkxUdp6p/DlUmObdk=")
    //
    // a = dns.rrset.from_text("www.example.net.", 3600, "IN", "A", "192.0.2.91")
    // buf = StringIO()
    // a.to_wire(buf)
    //
    // rrsig = dns.rrset.from_text("www.example.net.", 3600, "IN", "RRSIG", "A 8 3 3600 20300101000000 20000101000000 9033 example.net. kRCOH6u7l0QGy9qpC9l1sLncJcOKFLJ7GhiUOibu4teYp5VE9RncriShZNz85mwlMgNEacFYK/lPtPiVYP4bwg==")
    // signature = rrsig[0].signature
    // rrsig[0].signature = ''
    // signdata = rrsig[0].to_digestable() + buf.getvalue()
    //
    // print ('0x' + dnskey[0].to_digestable().encode('hex'), '0x' + signdata.encode('hex'), signature.encode('hex'))
    [
      // example.net.     3600  IN  DNSKEY  (256 3 8 AwEAAcFcGsaxxdgiuuGmCkVI
      //                  my4h99CqT7jwY3pexPGcnUFtR2Fh36BponcwtkZ4cAgtvd4Qs8P
      //                  kxUdp6p/DlUmObdk= );{id = 9033 (zsk), size = 512b}
      '0x0100030803010001c15c1ac6b1c5d822bae1a60a45489b2e21f7d0aa4fb8f0637a5ec4f19c9d416d476161dfa069a27730b6467870082dbdde10b3c3e4c54769ea9fc395498e6dd9',
      // www.example.net. 3600  IN  A  192.0.2.91
      '0x0001080300000e1070dbd880386d43802349076578616d706c65036e65740003777777076578616d706c65036e6574000001000100000e100004c000025b',
      // www.example.net. 3600  IN  RRSIG  (A 8 3 3600 20300101000000
      //               20000101000000 9033 example.net. kRCOH6u7l0QGy9qpC9
      //               l1sLncJcOKFLJ7GhiUOibu4teYp5VE9RncriShZNz85mwlMgNEa
      //               cFYK/lPtPiVYP4bwg==);{id = 9033}
      '0x91108e1fabbb974406cbdaa90bd975b0b9dc25c38a14b27b1a18943a26eee2d798a79544f519dcae24a164dcfce66c2532034469c1582bf94fb4f89560fe1bc2',
    ],
  ],
  [
    'P256SHA256Algorithm',
    // This test vector generated from the example in RFC6605 using the following Python script:
    // from StringIO import StringIO
    // import dns.rrset
    //
    // dnskey = dns.rrset.from_text("example.net.", 3600, "IN", "DNSKEY", "257 3 13 GojIhhXUN/u4v54ZQqGSnyhWJwaubCvTmeexv7bR6edbkrSqQpF64cYbcB7wNcP+e+MAnLr+Wi9xMWyQLc8NAA==")
    //
    // a = dns.rrset.from_text("www.example.net.", 3600, "IN", "A", "192.0.2.1")
    // buf = StringIO()
    // a.to_wire(buf)
    //
    // rrsig = dns.rrset.from_text("www.example.net.", 3600, "IN", "RRSIG", "A 13 3 3600 20100909100439 20100812100439 55648 example.net. qx6wLYqmh+l9oCKTN6qIc+bw6ya+KJ8oMz0YP107epXAyGmt+3SNruPFKG7tZoLBLlUzGGus7ZwmwWep666VCw==")
    // signature = rrsig[0].signature
    // rrsig[0].signature = ''
    // signdata = rrsig[0].to_digestable() + buf.getvalue()
    //
    // print ('0x' + dnskey[0].to_digestable().encode('hex'), '0x' + signdata.encode('hex'), signature.encode('hex'))
    [
      // example.net. 3600 IN DNSKEY 257 3 13 (
      //         GojIhhXUN/u4v54ZQqGSnyhWJwaubCvTmeexv7bR6edb
      //         krSqQpF64cYbcB7wNcP+e+MAnLr+Wi9xMWyQLc8NAA== )
      '0x0101030d1a88c88615d437fbb8bf9e1942a1929f28562706ae6c2bd399e7b1bfb6d1e9e75b92b4aa42917ae1c61b701ef035c3fe7be3009cbafe5a2f71316c902dcf0d00',
      // www.example.net. 3600 IN A 192.0.2.1
      '0x00010d0300000e104c88b1374c63c737d960076578616d706c65036e65740003777777076578616d706c65036e6574000001000100000e100004c0000201',
      //  www.example.net. 3600 IN RRSIG A 13 3 3600 (
      //               20100909100439 20100812100439 55648 example.net.
      //               qx6wLYqmh+l9oCKTN6qIc+bw6ya+KJ8oMz0YP107epXA
      //               yGmt+3SNruPFKG7tZoLBLlUzGGus7ZwmwWep666VCw== )
      '0xab1eb02d8aa687e97da0229337aa8873e6f0eb26be289f28333d183f5d3b7a95c0c869adfb748daee3c5286eed6682c12e5533186baced9c26c167a9ebae950b',
    ],
  ],
  [
    'RSASHA512Algorithm',
    // This test vector is the RSA/SHA-512 example from RFC 5702 section 6.2, the sibling of the
    // RSASHA256 vector above, which is section 6.1 of the same RFC. Same key owner, same record,
    // same validity, generated the same way.
    [
      // example.net. 3600 IN DNSKEY 256 3 10 (
      //         AwEAAdHoNTOW+et86KuJOWRDp1pndvwb6Y83nSVXXyLA3DLroROUkN6X
      //         0O6pnWnjJQujX/AyhqFDxj13tOnD9u/1kTg7cV6rklMrZDtJCQ5PCl/D
      //         7QNPsgVsMu1J2Q8gpMpztNFLpPBz1bWXjDtaR7ZQBlZ3PFY12ZTSncor
      //         ffcGmhOL )
      '0x0100030a03010001d1e8353396f9eb7ce8ab89396443a75a6776fc1be98f379d25575f22c0dc32eba1139490de97d0eea99d69e3250ba35ff03286a143c63d77b4e9c3f6eff591383b715eab92532b643b49090e4f0a5fc3ed034fb2056c32ed49d90f20a4ca73b4d14ba4f073d5b5978c3b5a47b6500656773c5635d994d29dca2b7df7069a138b',
      // www.example.net. 3600 IN A 192.0.2.91
      '0x00010a0300000e1070dbd880386d43800e9c076578616d706c65036e65740003777777076578616d706c65036e6574000001000100000e100004c000025b',
      // www.example.net. 3600 IN RRSIG A 10 3 3600 (
      //               20300101000000 20000101000000 3740 example.net.
      //               tsb4wnjRUDnB1BUi+t6TMTXThjVnG+eCkWqjvvjhzQL1d0YRoOe0Cbxr
      //               VDYd0xDtsuJRaeUw1ep94PzEWzr0iGYgZBWm/zpq+9fOuagYJRfDqfRe
      //               KBzMweOLDiNa8iP5g9vMhpuv6OPlvpXwm9Sa9ZXIbNl1MBGk0fthPgxd
      //               DLw= )
      '0xb6c6f8c278d15039c1d41522fade933135d38635671be782916aa3bef8e1cd02f5774611a0e7b409bc6b54361dd310edb2e25169e530d5ea7de0fcc45b3af48866206415a6ff3a6afbd7ceb9a8182517c3a9f45e281cccc1e38b0e235af223f983dbcc869bafe8e3e5be95f09bd49af595c86cd9753011a4d1fb613e0c5d0cbc',
    ],
  ],
  [
    'Ed25519Algorithm',
    // RFC 8080 section 6.1, first example. The RFC prints the RRSIG as "MX 3 3600 ...", dropping
    // the algorithm field; the signature is over algorithm 15 with the labels field 3. More
    // vectors, including RFC 8032 section 7.1, are in ed25519.ts.
    [
      // example.com. 3600 IN DNSKEY 257 3 15 (
      //         l02Woi0iS8Aa25FQkUd9RMzZHJpBoRQwAQEX1SxZJA4= )
      '0x0101030f974d96a22d224bc01adb915091477d44ccd91c9a41a11430010117d52c59240e',
      // example.com. 3600 IN MX 10 mail.example.com.
      '0x000f0f0300000e1055d4fc6055b94ce00e1d076578616d706c6503636f6d00076578616d706c6503636f6d00000f000100000e100014000a046d61696c076578616d706c6503636f6d00',
      // example.com. 3600 IN RRSIG MX 15 3 3600 (
      //         1440021600 1438207200 3613 example.com.
      //         Edk+IB9KNNWg0HAjm7FazXyrd5m3Rk8zNZbvNpAcM+eysqcUOMIjWoevFkj
      //         H5GaMWeG96GUVZu6ECKOQmemHDg== )
      '0x11d93e201f4a34d5a0d070239bb15acd7cab7799b7464f333596ef36901c33e7b2b2a71438c2235a87af1648c7e4668c59e1bde8651566ee8408a39099e9870e',
    ],
  ],
  [
    'MLDSA44Algorithm',
    // draft-westerbaan-dnssec-mldsa-04 section 6: example.com. DNSKEY 257 3 18, and its RRSIG
    // MX 18 2 3600 1440021600 1438207200 59829 example.com. More vectors, including NIST ACVP
    // ones, are in mldsa44.ts.
    [
      '0x01010312d7b2b47254aae0db45e7930d4a98d2c97d8f1397d1789dafa17024b316e9bec94fc9946d42f19b79a7413bbaa33e7149cb42ed5115693ac041facb988adeb5fe0e1d8631184995b592c397d2294e2e14f90aa414ba3826899ac43f4cccacbc26e9a832b95118d5cb433cbef9660b00138e0817f61e762ca274c36ad554eb22aac1162e4ab01acba1e38c4efd8f80b65b333d0f72e55dfe71ce9c1ebb9889e7c56106c0fd73803a2aecfeafded7aa3cb2ceda54d12bd8cd36a78cf975943b47abd25e880ac452e5742ed1e8d1a82afa86e590c758c15ae4d2840d92bca1a5090f40496597fca7d8b9513f1a1bda6e950aaa98de467507d4a4f5a4f0599216582c3572f62eda8905ab3581670c4a02777a33e0ca7295fd8f4ff6d1a0a3a7683d65f5f5f7fc60da023e826c5f92144c02f7d1ba1075987553ea9367fcd76d990b7fa99cd45afdb8836d43e459f5187df058479709a01ea6835935fa70460990cd3dc1ba401ba94bab1dde41ac67ab3319dcaca06048d4c4eef27ee13a9c17d0538f430f2d642dc2415660de78877d8d8abc72523978c042e4285f4319846c44126242976844c10e556ba215b5a719e59d0c6b2a96d39859071fdcc2cde7524a7bedae54e85b318e854e8fe2b2f3edfac9719128270aafd1e5044c3a4fdafd9ff31f90784b8e8e4596144a0daf586511d3d9962b9ea95af197b4e5fc60f2b1ed15de3a5bef5f89bdc79d91051d9b2816e74fa54531efdc1cbe74d448857f476bcd58f21c0b653b3b76a4e076a6559a302718555cc63f74859aabab925f023861ca8cd0f7badb2871f67d55326d7451135ad45f4a1ba69118fbb2c8a30eec9392ef3f977066c9add5c710cc647b1514d217d958c7017c3e90fd20c04e674b90486e9370a31a001d32f473979e4906749e7e477fa0b74508f8a5f2378312b83c25bd388ca0b0fff7478baf42b71667edaac97c46b129643e586e5b055a0c211946d4f36e675bed5860fa042a315d9826164d6a9237c35a5fbf495490a5bd4df248b95c4aae7784b605673166ac4245b5b4b082a09e9323e62f2078c5b76783446defd736ad3a3702d49b089844900a61833397bc4419b30d7a97a0b387c1911474c4d41b53e32a977acb6f0ea75db65bb39e59e701e76957def6f2d44559c31a77122b5204e3b5c219f1688b14ed0bc0b801b3e6e82dcd43e9c0e9f41744cd9815bd1bc8820d8bb123f04facd1b1b685dd5a2b1b8dbbf3ed933670f095a180b4f192d08b10b8fabbdfcc2b24518e32eea0a5e0c904ca844780083f3b0cd2d0b8b6af67bc355b9494025dc7b0a78fa80e3a2dbfeb51328851d6078198e9493651ae787ec0251f922ba30e9f51df62a6d72784cf3dd205393176dfa324a512bd94970a36dd34a514a86791f0eb36f0145b09ab64651b4a0313b299611a2a1c48891627598768a3114060ba4443486df51522a1ce88b30985c216f8e6ed178dd567b304a0d4cafba882a28342f17a9aa26ae58db630083d2c358fdf566c3f5d62a428567bc9ea8ce95caa0f35474b0bfa8f339a250ab4dfcf2083be8eefbc1055e18fe15370eecb260566d83ff06b211aaec43ca29b54ccd00f8815a2465ef0b46515cc7e41f3124f09efff739309ab58b29a1459a00bce5038e938c9678f72eb0e4ee5fdaae66d9f8573fc97fc42b4959f4bf8b61d78433e86b0335d6e9191c4d8bf487b3905c108cfd6ac24b0ceb7dcb7cf51f84d0ed687b95eaeb1c533c06f0d97023d92a70825837b59ba6cb7d4e56b0a87c203862ae8f315ba5925e8edefa679369a2202766151f16a965f9f81ece76cc070b55869e4db9784cf05c830b3242c8312',
      '0x000f120200000e1055d4fc6055b94ce0e9b5076578616d706c6503636f6d00076578616d706c6503636f6d00000f000100000e100014000a046d61696c076578616d706c6503636f6d00',
      '0x91dc921f3c01ecd7ed8d048017bb2709e29abb7368aa92cd835ea1fde1d957c2f76698b7d25911ca24b814b30c66a4e3cdb7f503f6d2860e2a6696259dfa9737cbaa15617d1841093a0b5ed4215d178182d39804054f3c2abc9f9c601ca5729a7f0f61b43c59aea9aa55258dfb582e5bb1f2514168d48b964e764aba1669b43264abe325fb9647cb8a7ed9377093c307eed2654d893f51568cd702173c1d98809fbe903d33872b39737f2bced71a3a6317b7a7a3c80118dfb0dcd59fcab2b450656bfe5d9fc24e58ae87e746247a06b939b92b04b4bacf3ce2e916342ff0214fd27651a8043557b13d7add3afa9537fca49e318b170a20df27b0a485c4ff63f806da3794a87c802fa782c62052e030ab1157f72a798a3c3de8150f6121010dbf1d54cedee3bcbe5a8b2bb9d65552b6fb66982882f612ace385160a5390e13304bd6606c6d278accc65e9bd970d70ec80057cac755b9a0e39d4b9a99854008e52b57bf3a2cd9adf085839d75a83cf304acf939bcdc87abaf991e0efd51e6694b3c7401eff56887e2d9612d6bd3abe6c188b419fabc55a2f64251ba1ba83085dff422c157f2c72ff3c87a70715d29ebd8ec20e7802e48ddad9a4da50f2f017cacf3bf14cea0a5f1e1e768f7a5efe90580480c4ef499b212f86717748123a1c6ddf9f6fa4f2b8092c81e9b2be29661321e3f49059aa23c6de759c42058b56e5ecfeac02609d30ff352d2371d3984890a70f78edf7840d954833bb1b3384b2704ecdb8545fd81b16bdda355fd6adbb3f7193002f523420a1b6d2392611f67d3de28dd215c2c47268e213c52f69a6f5c886a6e5d2ee837c7fb62e6e5353c1163c6f8a6549c5480a9c814f95033a07b347dffe0e79252f47f320e44c4d19e90f586ae01a9932034cc2f733160dc3ad22d03ff70188a2e7deda09ae44ae53d697a1d12a5b796145d32f0d4a93b4780c29ab39bde96669ba443406e2c6207c9f9ce810d9cc2d5eb0ff5ddafb23934f6594bc44a01ea17dd857d031d425dfa9e8c9ec268d4159a298ab08657a02479b755b13636ec3b5890659a98b5dc9b7c3677a01857f2ecb2fc8afc9967c3f13b61125690efbc3ef1c0dadbdf412afc7cd0b8965fca1ddc2bf1dd10f2ca4f70e1cc32e8b6d170d87a9acf9a9eb8852b78201ba242eb1d9b7490b168d0bda52c83cb32919776e12ff0350886b305daa06ea859860266ea5fbc6734b206fef6ac595397d20182b0c792e361a8ebbaf4397e579b02dad474bb8f6c631bd88ed9f1ce08bc399b03a963a8c2bad30d5723ec14ee3496ce811a888780511d5a4fddb9285304866146de44ebe593c8e7bc0cee9108f6304c13cd25bbb0f77f8cfefa27121d227960d6bffa4a7b792213f789b84e3ee77a598dd169ca160cc664a9ee8831897b0e451677c1d2a7efa943543edd6b55a22beebcc104be23f16407a8ea35ec0fb4a6722a2937b567c3311673f03f57961dadd3ffb25e10f483e4914ea445b1b35dadc314c2e3606b4c27244a6adf9a4b1fc6625ad267df95a38f1e48da853a6bac8b49cc6d5e7c7602bb99cfe6bb1c959174843391d4e66b80ad888671b5568b483c1e3effeef4fae0f4a9ca98dcbdb2a27c459504bcb0498c7178bdc504f17451b834e93f4d01b9d0e972d6d469f54a0b8f04c3b6522387bd4bcfd95a8db01a6d5e16b48bddedcc1a4443b490502dcc881f25154c6ac5af528e9ef77a90053873be408db3c9e0b1ad235c92f51eb1113feaa48942c20ccaf5f45562996988ccb0a447da60f565a3aee63992b81d55b20d52a8eccb21ab88f121cb626778d59d39d168030916b466c8a50847b366cb1e91bdc4f3c5f8496a2e68cd6bbe81857bf871abab1d89fb2b49b834c5600f2c065e88743867bf3e85d0e201edec46c781b0903bd57cfbfd7e316c3d66b53a6ed3862762555dec915d8c896ab9fe7273cbd6758e96aedb303de66b33933593dce5410d4af0cbe75866777583ef58b6bbd6eda88ce39e64b18203c746c55c39a1971ccdda5099eb0edc22d4463b4c79496ad4be22d8d640c08387c83fe0b17d4b6516185736d4c8a6b305af821d6307fe21608f42f0f482a40795dba757a00367b51fe52e6b38db8f3c755275c323468da34d5f58ad8aa158b0d527dcbc93dd375552007091fcced48e149e10c86ec1c959bb3b0e5ff9d848b831ba4f2579cbd6030d73a483d44913d42798f5f7ac1c5db4c2bf2d6fb57ea8f3b64c2136eacc81f65678d4e48e620a8f60afce1f2a0b79d4264ce165b3440c8f61746e4b37a499bf4c30cc12e51d86e94f6ad9d904d2177b1a8d2264141728a9709f56e4a9c3e96af9fa3c942f2541411a563f38a97cf14009be5de6558fb6bbe1e24bab62ddec49d532f9624ab986f5ae8c574d926a3f440382754460be67267c6a4910fd7f1ec73111d73839158a8045992520c0fe570658e7fd8a48806f08c78da1c8a302b62cafd60218dff9bc71f1f28f923ac5c0c7513647c8cf7e29265e8a97fac149e782866e6333fd377368ce8f0b23ec37328eacfd58e19ac00b39872eb3bdb4b34310639a6b864719614be0bfd60bf51fb5166ecac72ddc8e99c6ab25b0c4de9898dc3f7fa0bedb50e57b1efed3da36ca08b4335344659d0585d6819b1571b528db066dee2aef6d696d333b9df81d79627c59317fa1a16e8c5b19d9b5c9e9152230cb9c2fa2a1d4322f0222d2fbdce37e5793819106cf03e4fc5fdef4f7b603f2e6c0d76c9de54f9f0c7a429d4ff1e86ee80339dbb496d19e9c58e728585d26e76f43f1458ea264d476278f1c5d3f74182a54873afd800ed46a808d151cb2661023a27d8afdd2e5a6975bb3694ccad174ee966f1f9fa95fa45dc4589612b2ad625d05ae891c3dbba771892d36f9ce19f0dcee9a8878f16fb3d06172faa0a5ca1a9d79d03a9375992098bdd7d7b96f6e268f9aeacdc82b03a28caa74c90ca87672ea0a0b57c8f3cc3bef8728d173c3ca0faffd10f6113d5faae0c61e3795c9506c927359439970bcb780cbfb87f90979a84090f5608824fc9d659841f74ea190767ebdc8757c6faf86032da1786d678517cd0c1b2412ffe30c6d39abb72205869091089893cadca13eee985f9f96261928d50a9f28d6dd90c69c09d593c1b93ad45b2d7982bb883fc7b8d797f450f5198c51bea7a26ab14cda073819bc083d9d8fef1c40b4b17b82ee59ea983c6bf0b53d24c0fbed7ac171c5cc3f5f7d77fd746c95bc4c7fb2cea138b328dd50f11a9509f03ff7e1f6eb3dd9e49dbf9d2faf4fca3e1cdf5b3711c16171a1f4b5e739497b7c4d8fe0405111c20292a30648797a6b8bcbec3dce7eaf9fafd0b1b5d6a7a85959ca0b3bacad2dfebf1fe0e182e373b3f54555b839497a3adb0ced3e8000000000000000000000d233446',
    ],
  ],
] as const
