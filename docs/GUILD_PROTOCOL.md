# QuestLoom guild exchange, schema 2

The live `QuestLoomGuild1` format remains session-only. `QuestLoomGuild2` retains the existing optional guild intent messages `I<flags>,<dungeon>,<access>,<switching>` and `IX`. The only additional broadcast is discovery. Everything else uses targeted addon WHISPER. Verify distribution, sender and current roster membership on the receive event. No wider fallback on failure.

## Scope, identity and authority

Join project, lower-case realm and club ID prefixed with `club` (or unambiguous normalized guild name) with byte 31. If neither the guild nor the local realm name is readable, join the project, an empty realm field, the club-prefixed guild ID and the lower-case guild name with byte 31. A name alone cannot open the exchange. Resolve subjects and senders via roster GUID or unique realm-qualified fallback. Reject unresolved identities. The direct sender is the origin. A linked alt is a claim. No claim grants access. Each issuing character has a guild-scoped opaque publisher ID, generation and monotonic consent and content counters. Transport peer, publisher and subject can all differ.

The account stores category choices by guild scope and subject, with explicit additional senders per category. Before publishing, each sender reconciles its own grants against those choices. A new sender inherits only its own subject’s permissions. After roster verification, an unconfigured character with no prior grants or withdrawals starts with direct retained sharing for its own data, session-only live comparisons and no automatic outfit grant. An existing subject policy or a guild-wide withdrawal suppresses initialization. Changes and withdrawals advance each affected publisher’s local counters when it next logs in. The account policy stays local.

Within scope, the key is `publisher:subject:section:page`. Store local delivery peer, receipt time, trust and access age separately. Isolate hints with a leading `?`. Validate header and content before replacing a page. Duplicate records require no update. Resolve revision conflicts with the owner. Journal order has no bearing on ownership. A complete direct inventory reconciles missed withdrawals only after its count and hash match on a complete roster. Independent pages carry positive observations. Gaps cannot prove absence.

The receiver uses server seconds. Allow issuance up to 120 seconds ahead. Require observation no later than issuance and a future expiry within 90 days of observation (24 hours for active quests and materials). Apply local observation limits and the additional seven-day relay deadline from issuance. The epoch revoked by a withdrawal covers every revision of that grant. Keep withdrawal floors for 91 days apart from evictable profiles. Unsigned indirect withdrawals affect hints only. Regranting a category increases its epoch without changing the scan time.

## Framing

ASCII bodies are at most 255 bytes including separators. Numbers are canonical unsigned decimal unless specified. Times and counters fit 32 bits. Nonces, request IDs and tokens are eight hexadecimal characters. Publisher IDs are 16 hex characters. Base64url uses the standard URL-safe alphabet, MSB first with zero padding bits and no equals signs. H starts at 5381 and for each byte takes (33 × H + byte) modulo 2^32. Render eight lowercase hex characters. Hashes detect mismatches and help reconciliation. They provide no authentication.

Each line below gives fields in wire order. HELLO and ACK use no envelope. Every other targeted message starts with `senderNonce|recipientNonce|`. Capabilities are 0 or 2 with optional F (forward), U (accept hints), V (verification available). Handshake replies echo the challenge. Ignore stale nonces.

```text
H|2|nonce|dictionary|caps
K|2|nonce|dictionary|caps|publisher|generation|echo
M|token|sequence|offset|headerLength|headerSlice
E|tokenCount|H(sortedTokens)
G|request|token
D|request|token|part|partCount|encodedLength|payloadSlice
A|token|sequence
I|token
W|floor
W|floor|1
L
Q|request|H(subject + item)|subject64|item
R|request|token|result
Y|digest|count
J|digest|selector
B|digest|firstBucket|hashes
Z|floor
```

- Capability `G` in H and K enables direct character progress offers and withdrawals. Progress uses one page and cannot be relayed.
- Capability `O` in H and K enables the optional direct Dressing Room section. Send outfit offers and withdrawals only to peers advertising it. Older peers retain their existing section priorities and dictionary.
- M advertises one header. Token = H(header). Sequence zero means direct. Offset starts at 1 and advances by 175 bytes. E ends a direct baseline. Hash sorted tokens concatenated without separators. G requests only missing data. D uses 1-based parts of 180 encoded bytes except the last, at most 32 parts and 4,268 encoded bytes total. No decompressor or executable data. Validate length, duplicate consistency, hash and decoded schema before A. I invalidates a token. L ends presence.
- W revokes one category. The optional 1 marks a former hint grant. Character and publisher withdrawal enumerate the affected grants. Floor fields are `publisher,generation,origin64,subject64,section,epoch`. Z carries a forwarded hint withdrawal.
- Q is a manual comparison using a numeric item string up to 140 bytes within the body limit. R returns one of clear, possible, none, review or unavailable. Deduplicate for 30 seconds. Recheck permission before replying.
- Reject malformed, excessive or unauthorized units locally without reflecting data. No NACK or chat fallback. Payload assemblies expire after 15 seconds idle with one retry, two per peer and 16 total. Up to eight partial headers per peer. Back off on throttle with jitter. Hard failures can suspend transfers until rediscovery. Live coalescing is five seconds, heartbeat 55 and timeout 120. The provisional shared allowance is 500 body bytes/s with a 750-byte burst and up to 12 queued jobs per pump. Withdrawals and interactive results precede bulk traffic.

## Header and content

The header is at most 480 bytes and has 17 comma-separated fields. The final comma remains for an empty signature.

```text
2,dictionary,publisher,generation,origin64,subject64,section,page,pages,epoch,revision,observedAt,issuedAt,expiresAt,audience,H(encodedPayload),signature
```

Decoded identities use 1–96 bytes without control characters or pipes. Pages are 1-based through 65535. Build-specific pages use the group number. The dictionary is `g1t794a4aad` for gear and ranks, `ids` otherwise. Skip incompatible gear and rank data. Audience S means direct session, D direct retention, U forwardable low-risk hints and G verified-only forwarding. The live build issues no G grants. Verification takes scope, publisher, canonical bytes and signature (up to 128 URL-safe characters). Canonical bytes concatenate scope, a zero byte, the unsigned header including the last comma and the encoded payload. Only the injected test verifier has an independent trusted binding.

Base64url-encode the following raw payloads. Numeric lists use comma separators. See `GuildWire.Parse` and `GuildManifest.latest` for enum and combination tables.

| Section | Raw layout |
| --- | --- |
| basic, zone, roles | Respectively race/class combination and level, map ID, or role and travel flags |
| gear | 1 byte combination, 1 byte active group (0 current only), then for each group 1 byte level, 1 byte tree, 4-byte big-endian observation. Follow with 34 six-bit codes packed MSB first into 26 bytes. Absent group has zero metadata and unknown codes. |
| talents, ranks | Totals use group, active group and three totals. Ranks use class byte, group byte and three bits per node in catalog order, MSB first with zero trailing bits. Validate node maximum, tier and prerequisites. |
| outfit | One direct page with 18 comma-separated v1 appearance values in original order. Accept only -1, 0 and canonical positive decimal integers through 2147483647. Preserve duplicate values. The command prefix stays local. A grant is bound to the imported appearance, including for alts. |
| exact | Group then 17 numeric item strings up to 180 bytes each. A dash means empty and ? means unavailable. |
| progress | Unsigned varints per series. ID (0 wallet, 1 XP, otherwise profession skill line), sample count (1–12), then samples. Each sample starts with seconds since epoch for the first or a positive delta thereafter, followed by copper, level/XP/XP maximum, or skill rank. The latest timestamp must match the header. |
| professions, reputation | Up to 16 profession index and rank pairs, or pursuit mask and eight standings (0–7) |
| materials, active | Priority 0–3 and up to 20 item ID and quantity pairs (1–1000 each), or up to 100 quest ID, stage (0 objective, 1 turn-in) and 16-bit objective mask triples |
| pins, history, recipes | ID pages. Recipes prepend the decimal skill ID and a colon. |

ID pages use up to 512 ascending positive IDs. Choose the shorter encoding including selector. Use ASCII d followed by positive delta varints starting at zero on ties. Each unsigned varint starts with the least significant seven bits and sets bit 7 when another byte follows. ASCII b encodes the minimum ID as a varint followed by a bitmap, bit zero of the first byte for that minimum. IDs 1 through 8 encode as hex 62 01 ff. Pages are self-contained. No DEFLATE or inter-record delta negotiation is required.

## Golden exchange

Synthetic A sends a basic profile to B. The final comma on the manifest is significant. `tests/guildexchange.lua` checks the header, payload and hashes.

```text
H|2|11111111|g1t794a4aad|2
K|2|22222222|g1t794a4aad|2|fedcba9876543210|1800000000|11111111
K|2|11111111|g1t794a4aad|2|0123456789abcdef|1800000000|22222222
11111111|22222222|M|96ed1c93|0|1|98|2,ids,0123456789abcdef,1800000000,QQ,QQ,basic,1,1,1,2,1800000000,1800000000,1800086400,D,c19d7d45,
11111111|22222222|E|1|45eba5fd
22222222|11111111|G|44444444|96ed1c93
11111111|22222222|D|44444444|96ed1c93|1|1|6|MSwyOA
22222222|11111111|A|96ed1c93|0
```

## Relay repair

Filter for current peer and consent before hashing. Rotate through eligible peers every five minutes plus jitter. When both directions qualify the lower identity initiates. Journal up to 4,096 recent changes per session, coalescing by cache key. Retain contiguous acknowledgements per peer. Cursor loss falls back to exact comparisons. The durable records and withdrawal floors survive normal reload. The cursors are session-local.

Bucket number is 1 + H(key) modulo 64. Hash each sorted concatenation of tokens and hash the concatenated bucket hashes for Y. J selector * requests a full list for an empty or small inventory. ? requests B packets of 16 consecutive bucket hashes each. A 64-character binary mask requests divergent buckets. =N audits one rotating bucket when digests match. Serve eligible changes and repair entries through M, G, D and A with a positive sequence. Preserve original header, payload and deadlines. No promise of convergence without overlap.

## Equipment model revision 1

The shared function in `GuildGearModel.lua` fixes stat weights, DPS in hundredths, class, armor, weapon, slot, level and item pool rules. Sum weighted stats plus weighted DPS and round with floor(value + 0.5). Use the level at scan (1–60), slot order 1, 2, 3, 5 through 18 and the selected build. Personal planner settings do not affect this model.

| Class | Default | Tree 1 | Tree 2 | Tree 3 |
| --- | --- | --- | --- | --- |
| Warrior | melee | melee | melee | tank |
| Paladin | melee | heal | tank | melee |
| Hunter | ranged | ranged | ranged | ranged |
| Rogue | melee | melee | melee | melee |
| Priest | spell | heal | heal | spell |
| Shaman, Druid | melee | spell | melee | heal |
| Mage, Warlock | spell | spell | spell | spell |

For N distinct ascending scores use 1 + floor(62 × zero-based rank / N). Retain inclusive bucket limits. Code 0 is confirmed empty and 63 is unknown. Reject impossible buckets. A supported drop above the maximum can be a clear gain. Above the minimum through the maximum is possible. At or below the minimum is no gain. These are model estimates. Check eligibility, binding, identity, freshness, actual suffix, unique rules and hand tradeoffs before claiming a gain. Unmodeled scores, unresolved effects and unsupported scaling need review.
