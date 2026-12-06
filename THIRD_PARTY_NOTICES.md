# Third-party notices

Shellet is built on the open-source packages below. Swift Package Manager fetches them
at build time; none of their code is copied into this repository. Builds of the app
include them, so their licences and notices travel with every build.

| Package | Used for | Licence | Copyright |
| --- | --- | --- | --- |
| [RoyalVNCKit](https://github.com/royalapplications/royalvnc) | VNC (the remote screen) | MIT | 2025 Royal Apps |
| [Citadel](https://github.com/orlandos-nl/Citadel) | SSH (Mac controls) | MIT | 2022 Orlandos |
| [CryptoSwift](https://github.com/royalapplications/CryptoSwift) (Royal Apps fork) | VNC authentication | CryptoSwift licence (below) | 2014-3099 Marcin Krzyżanowski |
| [BigInt](https://github.com/attaswift/BigInt) | VNC authentication | MIT | 2016-2017 Károly Lőrentey |
| [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) | The SSH terminal | MIT | 2019-2026 Miguel de Icaza; 2017-2019 the xterm.js authors; 2014-2016 SourceLair Private Company; 2012-2013 Christopher Jeffrey |
| [Cstb](https://github.com/troughton/Cstb) | Used by RoyalVNCKit | MIT or public domain | 2017 Sean Barrett |
| [swift-nio-ssh](https://github.com/Joannis/swift-nio-ssh) (Joannis fork) | SSH protocol | Apache 2.0 | Apple Inc. and the SwiftNIO project authors |
| [swift-nio](https://github.com/apple/swift-nio) | Networking | Apache 2.0 | Apple Inc. and the SwiftNIO project authors |
| [swift-crypto](https://github.com/apple/swift-crypto) | Cryptography | Apache 2.0 | Apple Inc. and the SwiftCrypto project authors |
| [swift-asn1](https://github.com/apple/swift-asn1) | Key formats | Apache 2.0 | Apple Inc. and the SwiftASN1 project authors |
| [swift-log](https://github.com/apple/swift-log) | Logging | Apache 2.0 | Apple Inc. and the Swift Logging API project authors |
| [swift-atomics](https://github.com/apple/swift-atomics) | Concurrency | Apache 2.0 | Apple Inc. and the Swift project authors |
| [swift-collections](https://github.com/apple/swift-collections) | Data structures | Apache 2.0 | Apple Inc. and the Swift project authors |
| [swift-system](https://github.com/apple/swift-system) | System calls | Apache 2.0 | Apple Inc. and the Swift System project authors |
| [swift-argument-parser](https://github.com/apple/swift-argument-parser) | Used by SwiftTerm's tools | Apache 2.0 | Apple Inc. and the Swift project authors |

Exact versions are pinned in `project.yml` and resolved by Xcode.

## MIT licence

Applies to RoyalVNCKit, Citadel, BigInt, Cstb and SwiftTerm, each with its own copyright
line from the table above.

```
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## CryptoSwift licence

```
Copyright (C) 2014-3099 Marcin Krzyżanowski <marcin.krzyzanowski@gmail.com>
This software is provided 'as-is', without any express or implied warranty.

In no event will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,including commercial applications, and to alter it and redistribute it freely, subject to the following restrictions:

- The origin of this software must not be misrepresented; you must not claim that you wrote the original software. If you use this software in a product, an acknowledgment in the product documentation is required.
- Altered source versions must be plainly marked as such, and must not be misrepresented as being the original software.
- This notice may not be removed or altered from any source or binary distribution.
- Redistributions of any form whatsoever must retain the following acknowledgment: 'This product includes software developed by the "Marcin Krzyzanowski" (http://krzyzanowskim.com/).'
```

This product includes software developed by the "Marcin Krzyzanowski"
(http://krzyzanowskim.com/).

## Apache License 2.0

Applies to the swift-* packages. Full text:
https://www.apache.org/licenses/LICENSE-2.0. Their NOTICE files are in each
package's repository (for example
[swift-nio's NOTICE.txt](https://github.com/apple/swift-nio/blob/main/NOTICE.txt)).
