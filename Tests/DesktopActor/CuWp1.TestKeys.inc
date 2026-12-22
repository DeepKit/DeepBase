// TEST-ONLY RSA-2048 keypair (SPKI public + PKCS#1 private, full-length fields for BCrypt) for CU-WP1 isolated user_self root tests.
const
  USER_SELF_TEST_PUBLIC_PEM =
    '-----BEGIN PUBLIC KEY-----' + sLineBreak +
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA4xpvLnGCP3a2Hdqxrrra' + sLineBreak +
    'JUTwaKD2FsWRe6g3ExQSBwubdC0DXbeLoKMw22ClZaGxu3vhUC5R9z65/AdXmon9' + sLineBreak +
    'dcaCUXZL5PZ94qSUrfMiqoNl5X9l3gWOAClFUHt+/1YAyQHnj7fRwbMhRaZJwkRM' + sLineBreak +
    '8WvQv96sC28s7IGiSZAwUsGU8sb9x25wxbuiYdMgumRa+1oqgtLPFU52r9Oooyzm' + sLineBreak +
    'lCuHLUkK4RiFkQXKUTSfZIJewVyj1jRTjh3oxF78sg/hxIjL6B9NNTeSFMD4yKfa' + sLineBreak +
    'decNjtro2ONW86QMmEJTC5QjGTsi6eSvEKTQwIfATx06/WF26maJ5i0Y89gHdAyZ' + sLineBreak +
    'gwIDAQAB' + sLineBreak +
    '-----END PUBLIC KEY-----';
  USER_SELF_TEST_PRIVATE_PEM =
    '-----BEGIN RSA PRIVATE KEY-----' + sLineBreak +
    'MIIEowIBAAKCAQEA4xpvLnGCP3a2HdqxrrraJUTwaKD2FsWRe6g3ExQSBwubdC0D' + sLineBreak +
    'XbeLoKMw22ClZaGxu3vhUC5R9z65/AdXmon9dcaCUXZL5PZ94qSUrfMiqoNl5X9l' + sLineBreak +
    '3gWOAClFUHt+/1YAyQHnj7fRwbMhRaZJwkRM8WvQv96sC28s7IGiSZAwUsGU8sb9' + sLineBreak +
    'x25wxbuiYdMgumRa+1oqgtLPFU52r9OooyzmlCuHLUkK4RiFkQXKUTSfZIJewVyj' + sLineBreak +
    '1jRTjh3oxF78sg/hxIjL6B9NNTeSFMD4yKfadecNjtro2ONW86QMmEJTC5QjGTsi' + sLineBreak +
    '6eSvEKTQwIfATx06/WF26maJ5i0Y89gHdAyZgwIDAQABAoIBACZn0wOMqJUo8zVr' + sLineBreak +
    'RX8iFEAXP3zCM7u4H5lE4kN0snPEj75+2kHgB1ncHygKWQ4t4QuusHTJ0Iy6a+Nm' + sLineBreak +
    'Lndw/I8NSf6SvdTzpmhMouQj6OnjHLlJ6SU51UDLufAZYmm11p4nl0xjrrJOI8NO' + sLineBreak +
    'ksyqlkSBkiTQeFHatEMuzQ4Zt0JXLtaqo/1Zi3lkXmNLVurUTtWG/tvRcC3s1jEE' + sLineBreak +
    'Wnmr2IEppxOVzZANUb6XG6rqFxJCWuMaYeI1Kknp46FZqSqbWRmkwqGJLs1qiC/+' + sLineBreak +
    'ftApzLRNcnP5sgCoGgTqVgQEY6Hbsha2fNYBe7eANlsy67HceLHlLdAsp/fkTtLV' + sLineBreak +
    'lwd3IekCgYEA8Zi+5Wi85yEiiGw3apU+A6VsGb+1ZUpLjrdjb+vEkXzDSJLLIm8/' + sLineBreak +
    'OlxucKkogDDrM+4SzFzPZPCvmbYUC5eDbPUZv1Xk7ANHQOzF0vZ4wYaDpJZkLYik' + sLineBreak +
    'ByymtpZc0qWOH4axUbufqHiAy0o9xuKf+O0ZWiZWXJklfUM1jtaWC1UCgYEA8KR9' + sLineBreak +
    'a4wvYcyzWKgG4iTMT6u4svyfht2VBi/FBxPLPGA7osyMhqBNb/rw37I3XMwHxM/j' + sLineBreak +
    'AfwbccoHpZO5x39Ky1BrL3Fo0qQJjLcDj12ddv1WFn/XHzqrxCuBe9WhalteFuti' + sLineBreak +
    'fash5kHBEigeEQ77o87HBZzyWoPV/9GEbFk6AXcCgYB3sqvx0WC2Ss5nNOaH4gVl' + sLineBreak +
    'nRHf+AGRe6vPu8CCdRdg1aWTUVdfaiqzaZQ2MTkluhbuFagupFUEt9LonzNzQtAU' + sLineBreak +
    'raLiD1ZqMH2fBzBEA2V0zIZwhyp+/NH31AGNORYoL2oo6Hz197V0rK9zCQdugF2t' + sLineBreak +
    '4RrMdW4YVrAiTag9asfQOQKBgA0I+/o9Z7umePiOcYECeUa/iIu5f3KwwgfJwqR1' + sLineBreak +
    'gAbPN6vD5MDOIiO0tiOH5dPTAYC5uhQ7cckiJnPjoqaZ0JVez8+MFx+B3zqOF1VG' + sLineBreak +
    'vubZJjalyiNY7ED+Ek+A7PNz647WRUmFYZq1aR3wqmBGLX9cDg/Rxpb8mTT4RnIQ' + sLineBreak +
    'C0JVAoGBAMrxUfFV0Y66w512CF/nMWY4JyRIxRO7YCfzfQEHiMB30pTKoJK93Vxv' + sLineBreak +
    '5b/lFJSgHwaAI6cYk6jW6RAPmdHR7PFnybpzvJZCdzhu0PPhdw0qbmyufxhBmIFa' + sLineBreak +
    'ShIRZjvqDV781qr6KSZlJvKH/JZF5rsKnut/znFVrmtXSm+yH2ik' + sLineBreak +
    '-----END RSA PRIVATE KEY-----';

  USER_SELF_ED25519_PUB_B64 = 'ebVWLo/mVPlAeLES6KmLp5AfhTrmlb7X4OORC60ElmQ=';
  USER_SELF_ED25519_MANIFEST_PREFIXED_SIG = 'YLJGpaAiEOhzezY2X4mrioGiM3zE9ELbpdb7ctFpj9Cep2bbLrlU/7rpDqybq2F3jDR+g7UBSFsLvbilIt8LAQ==';
  USER_SELF_ED25519_MANIFEST_RAW_SIG = 'sWmCIiGKxZenktxeKxB6e0CQrq/8dXbpTJTt6/nrxrOZo0zfoGCZ0AtVOwS7XCOYAF9xuvpbIPwkeL8VAQonDQ==';
