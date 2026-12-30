import CoreGraphics
import Foundation

/// Exact poster coordinates for the three supplied outfits. The silhouette includes
/// props, thin strands and openings in the pose. No redrawing or online segmentation.
enum PosterMask {
    /// The poster guides use the uncut file so saved face/prop pins are stable.
    /// Only the desktop camera ignores empty paper above and below the figure.
    static func standingBand(_ detail: String) -> CGRect {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let outline: CGRect
        let sourceHeight: CGFloat
        switch detail {
        case "披风": outline = adult.boundingBoxOfPath; sourceHeight = 1700
        case "袖口": outline = teen.boundingBoxOfPath; sourceHeight = 1700
        case "手套": outline = little.boundingBoxOfPath; sourceHeight = 1700
        case "铃铛": outline = teatime.boundingBoxOfPath.offsetBy(dx: -247, dy: -182); sourceHeight = 1458
        default: return unit
        }
        let band = CGRect(x: 0, y: outline.minY / sourceHeight, width: 1, height: outline.height / sourceHeight)
            .intersection(unit)
        return band.height > 0.5 ? band : unit
    }

    /// All guides use a height of 1700. Keep the full canvas to preserve rig coordinates.
    static func render(_ name: String, _ source: CGImage) -> CGImage? {
        let shape: CGPath
        let width: CGFloat
        switch name {
        case "大挽昼": shape = adult; width = 1001
        case "中挽昼": shape = teen; width = 1074
        case "小挽昼": shape = little; width = 1006
        default: return nil
        }
        let w = CGFloat(source.width), h = CGFloat(source.height)
        guard w > 1, h > 1, w <= 8192, h <= 8192,
              abs(w - width * h / 1700) <= max(2, w * 0.002),
              let context = CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        var transform = CGAffineTransform(a: w / width, b: 0, c: 0, d: -h / 1700, tx: 0, ty: h)
        guard let outline = shape.copy(using: &transform), !outline.isEmpty else { return nil }
        context.setShouldAntialias(true)
        context.addPath(outline)
        context.clip(using: .evenOdd)
        context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    /// Tiny subset of SVG path syntax for our constant compact cubic/line guides.
    /// Never feed untrusted package data to this parser.
    private static func guide(_ source: String) -> CGPath {
        let tokens = source.split(whereSeparator: { $0.isWhitespace })
        var i = 0, invalid = false
        let path = CGMutablePath()
        func point() -> CGPoint {
            guard i + 1 < tokens.count, let x = Double(tokens[i]), let y = Double(tokens[i + 1]),
                x.isFinite, y.isFinite
            else { invalid = true; return .zero }
            defer { i += 2 }
            return CGPoint(x: x, y: y)
        }
        while i < tokens.count {
            let verb = tokens[i]
            i += 1
            switch verb {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "Q":
                let a = point(), b = point()
                path.addQuadCurve(to: b, control: a)
            case "C":
                let a = point(), b = point(), c = point()
                path.addCurve(to: c, control1: a, control2: b)
            case "Z": path.closeSubpath()
            default: return CGMutablePath()
            }
            if invalid { return CGMutablePath() }
        }
        return path
    }

    private static let adult = guide("""
    M 0 101 L 19 110 Q 15 124 23 130 L 36 151 L 52 153 L 52 179 L 41 191
    L 49 191 L 41 281 L 18 278 L 102 396 Q 123 394 152 392
    Q 140 388 139 380 Q 144 392 163 391 L 189 392 L 252 360
    Q 225 357 209 347 Q 181 352 185 368 Q 176 361 176 349 Q 142 350 148 370
    Q 138 333 180 324 Q 184 315 195 311 Q 212 305 246 307
    Q 223 299 210 287 Q 187 283 168 301
    Q 162 313 181 313 Q 167 324 157 311
    C 157 302 184 274 236 277 Q 248 257 260 250 Q 253 266 253 280
    C 343 302 392 237 415 214 L 415 194 Q 398 207 405 172 Q 418 140 435 115
    L 415 99 L 402 99 Q 402 64 430 41 L 455 33 L 454 0 L 466 0 L 479 34
    L 476 49 L 469 39 L 446 71 L 444 91 Q 461 69 475 65
    Q 483 63 493 58 Q 523 53 550 69 L 544 54 L 521 33 L 505 31 L 502 0 L 517 0
    L 523 24 L 541 17 L 559 25 L 584 67 L 573 70 L 567 88 L 581 102
    Q 596 115 590 145 Q 601 160 604 181 C 624 201 647 221 633 243
    L 647 248 L 659 256 L 687 272 L 725 277 L 752 286 L 766 300 L 770 313
    L 761 322 Q 810 349 822 378 Q 782 426 778 445 L 783 468 L 757 507
    L 752 513 Q 739 566 752 595 C 762 631 807 678 799 748
    C 790 918 689 1014 564 1078 L 544 1161 L 667 1389 L 678 1396 L 682 1404 L 687 1408
    L 708 1478 L 657 1427 L 656 1416 L 650 1409 L 652 1405 L 548 1232 Q 529 1284 528 1359
    L 518 1382 Q 525 1443 545 1486 Q 552 1511 535 1532 L 492 1531
    L 474 1506 L 470 1405 L 466 1372 L 453 1361 L 446 1360 L 448 1350
    L 439 1337 L 446 1302 L 444 1292 L 451 1288 L 445 1272 L 436 1256
    L 440 1255 L 435 1240 Q 426 1240 429 1227 L 433 1224
    C 421 1192 392 1129 398 1072 L 404 1020 L 364 991 L 340 1020
    Q 343 955 336 900 Q 315 986 276 1030 C 246 1147 142 1205 61 1208
    L 76 1196 L 19 1207 Q 75 1138 71 1090 Q 119 1044 158 950
    C 103 979 55 990 0 1016 L 0 1013 C 77 969 173 757 209 637
    L 184 590 L 173 590 L 145 535 L 136 529 L 129 505 L 118 483
    Q 67 518 85 556 Q 90 565 103 563 C 76 574 65 524 112 470
    L 84 421 Q 53 417 54 447 Q 50 416 76 407 L 0 273 Z

    M 176 515 L 185 493 Q 186 507 200 514 Q 186 502 195 479
    Q 234 494 281 495 L 221 609 L 205 582 L 209 572 Z
    M 117 425 L 128 443 L 137 433 Q 128 427 117 425 Z
    M 254 288 Q 292 291 319 288 Q 276 309 254 288 Z
    M 407 188 Q 411 163 425 146 L 416 190 Z
    M 605 198 Q 645 225 630 237 L 620 230 Z
    M 404 463 L 420 440 L 424 470 L 405 489 Z
    M 558 487 L 571 453 L 591 476 L 589 498 L 567 526 L 562 531 Z
    M 565 549 L 592 518 L 593 531 L 566 567 Z
    M 473 1008 Q 478 1014 485 1011 L 491 1052 L 473 1023 Z
    M 480 1118 L 501 1154 L 489 1195 L 483 1210 Z
    """)

    private static let teen = guide("""
    M 390 0 L 400 0 Q 456 61 475 96 L 500 98 L 502 94 L 514 38 L 504 0
    L 527 0 L 548 34 L 546 52 L 555 71 L 568 87 L 574 86 Q 599 48 633 30
    Q 656 52 659 103 Q 681 163 718 172 Q 760 194 804 183
    Q 739 201 689 174 Q 723 221 785 239 Q 836 254 837 275
    C 906 311 883 342 866 356 L 853 362 Q 841 385 810 398
    Q 805 468 753 491 Q 775 479 782 461 Q 755 485 714 488
    L 714 500 L 745 499 L 712 518 Q 700 575 673 570
    Q 661 568 655 550 L 622 574 Q 684 600 724 693 L 663 655
    Q 731 717 771 786 C 826 833 886 909 882 966 C 881 1025 815 1056 776 1050
    Q 861 1117 919 1105 Q 930 1147 914 1176 L 920 1220
    Q 932 1259 927 1271 Q 900 1279 872 1275 L 833 1279 Q 797 1296 772 1294
    L 770 1249 Q 766 1304 748 1334 L 739 1333 L 716 1283 L 695 1261
    L 683 1236 L 662 1225 L 624 1194 Q 642 1264 615 1404 Q 626 1356 690 1319
    Q 681 1350 659 1376 Q 724 1361 744 1346 C 707 1420 669 1451 614 1456
    Q 657 1471 677 1508 L 629 1496 L 624 1510 L 635 1538 L 627 1554
    L 618 1627 L 596 1627 L 591 1590 L 564 1626 L 466 1629
    L 499 1600 L 509 1586 L 520 1572 L 526 1529 L 536 1523 L 533 1508 L 540 1497
    C 551 1359 540 1201 526 1157 L 305 1102 Q 254 1090 252 1041
    Q 251 1028 264 1003 L 353 845 L 321 815 Q 244 916 138 996 L 139 964
    Q 48 971 15 952 Q 143 979 200 910 L 286 791 L 268 793 L 281 776
    L 266 784 L 269 772 L 227 734 Q 243 707 237 681 L 219 682 L 211 654
    L 210 695 Q 205 682 194 682 L 141 702 L 154 639 L 126 609 Q 146 612 175 632
    L 170 613 L 144 597 L 129 572 L 49 503 L 45 511 L 32 502 L 34 491
    L 16 484 L 4 478 L 4 423 L 21 437 Q 52 414 96 436 L 103 449 L 131 448
    L 125 435 L 152 442 Q 216 456 243 447 L 289 437 L 276 455 L 316 459
    Q 338 436 400 421 L 411 402 L 443 404 L 450 394 L 450 402 L 470 392 L 490 354
    Q 468 378 421 396 L 409 402 Q 484 365 496 317 Q 427 352 336 353 L 307 380 Q 291 395 306 397
    Q 273 389 308 342 Q 294 311 336 291 C 367 270 399 304 464 287
    Q 451 246 454 208 L 434 194 L 400 173 L 391 131 Q 404 95 428 76 L 427 61 Z

    M 767 1042
    Q 801 1031 806 1000 Q 787 1007 752 990 Q 822 972 816 884
    Q 811 839 758 809 Q 763 820 738 822 Q 735 843 722 855 L 716 833
    L 693 843 L 691 824 L 682 841 L 684 867 L 655 853 L 640 860 L 641 854
    L 617 856 L 616 851 L 597 863 L 597 888 Z

    M 334 314 Q 345 291 377 301 Q 352 305 334 314 Z
    M 437 124 L 455 96 L 462 99 L 457 116 Z
    M 76 479 Q 107 468 137 473 L 131 489 L 206 494 L 267 518 L 261 500 L 284 506
    L 278 526 L 256 552 L 219 566 Q 190 561 184 541 Q 187 568 211 585
    L 198 590 L 175 562 L 145 551 Z
    M 278 548 Q 275 588 313 599 Q 328 605 336 599 Q 311 603 307 574
    L 317 577 L 309 569 Q 317 548 366 535 Q 404 543 445 533 L 449 576 L 438 595 L 422 600
    L 418 612 L 404 618 L 400 626 L 345 651 L 323 630 Q 295 645 268 644 L 267 631
    L 246 625 L 247 616 Q 266 627 280 618 Q 263 614 264 601 Z
    M 601 508 L 618 474 L 632 502 L 632 516 Q 601 526 587 549 Z
    M 363 1022 L 458 935 Q 472 1005 496 1058 Q 427 1023 363 1022 Z
    M 591 1044 L 602 1076 L 592 1071 Z
    """)

    private static let little = guide("""
    M 283 271 Q 276 254 279 237 Q 272 205 292 201 Q 330 195 344 185 L 344 174 L 348 161
    L 367 169 Q 373 158 380 156 L 380 161 Q 388 155 399 154 Q 431 141 473 163
    Q 484 160 476 155 Q 496 133 495 165 Q 512 148 510 174 Q 506 162 492 172
    Q 514 187 520 207 L 532 228 L 522 241 L 520 259 L 532 280 L 518 289
    Q 507 314 494 325 Q 483 360 464 366 L 458 382 Q 478 385 485 367
    L 492 375 L 503 363 Q 515 390 502 402 L 524 409 Q 507 432 494 432
    Q 495 443 490 448 Q 482 440 475 443 L 472 452 Q 491 470 502 499
    L 518 496 Q 505 481 513 466 Q 535 479 555 478 Q 582 467 613 465
    Q 617 443 630 458 Q 638 453 647 460 Q 658 449 664 475 L 674 481 L 693 496
    C 821 467 851 564 843 691 Q 843 769 780 820 Q 726 854 731 872
    Q 744 876 793 809 C 877 710 956 830 953 927
    Q 950 990 898 1052 Q 891 1172 801 1230 C 755 1260 671 1284 660 1205
    L 652 1112 Q 645 1097 637 1115 C 625 1148 681 1197 618 1272
    Q 589 1328 541 1368 L 542 1391 Q 558 1447 542 1458 Q 529 1475 501 1466
    Q 481 1459 495 1402 Q 433 1432 366 1361 L 297 1354 L 304 1376
    Q 345 1420 368 1428 Q 387 1419 389 1437 Q 387 1458 312 1470
    L 292 1463 L 296 1478 L 263 1485 L 246 1431 Q 236 1421 244 1392
    C 235 1362 262 1318 207 1231 L 222 1196 L 232 1199
    Q 215 1132 240 1076 Q 139 1030 162 917 Q 170 865 212 824
    L 193 801 Q 151 834 139 826 Q 130 821 149 801 L 166 757 L 173 737 L 190 719
    L 250 599 L 286 548 L 286 518 L 276 517 L 277 509 L 286 502 L 286 487 L 289 485
    Q 277 440 281 400 L 276 414 L 263 414 L 230 435 L 223 458 Q 212 457 211 451 L 196 467 L 187 459
    Q 130 465 151 430 L 165 410 Q 149 395 152 377 Q 167 390 200 385
    Q 210 352 238 359 L 247 350 Q 240 338 250 323 Q 211 357 208 314
    Q 218 324 228 317 Q 197 288 227 265 L 230 272 L 260 283 L 278 295 Q 266 270 283 271 Z

    M 285 218 L 290 206 L 301 204 Z
    M 287 326 L 290 311 Q 303 318 316 310 Q 335 315 350 308 L 358 314 L 354 325
    Q 331 319 333 329 Q 310 309 287 326 Z
    M 427 501 L 431 472 L 483 542 L 474 574 C 442 541 429 536 427 501 Z
    M 312 1084 Q 360 1087 430 1036 L 440 1057 L 306 1109 Z
    """)
    /// Full-resolution guide for the supplied 1080 × 1670 afternoon poster.
    /// Position the costume in the same 642 × 1458 space as its motion rig.
    static func cafe(_ source: CGImage) -> CGImage? {
        let sx = CGFloat(source.width) / 1080
        let sy = CGFloat(source.height) / 1670
        guard abs(sx - sy) < 0.005, min(sx, sy) > 0.04 else { return nil }
        let w = Int((642 * sx).rounded()), h = Int((1458 * sy).rounded())
        guard w > 1, h > 1, w < 8192, h < 8192, let context = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let x = CGFloat(w) / 642, y = CGFloat(h) / 1458
        var affine = CGAffineTransform(a: x, b: 0, c: 0, d: -y, tx: -247 * x, ty: 1640 * y)
        guard let silhouette = teatime.copy(using: &affine), !silhouette.isEmpty else { return nil }
        context.setShouldAntialias(true)
        context.addPath(silhouette)
        context.clip(using: .evenOdd)
        context.draw(source, in: CGRect(x: -247 * x, y: -30 * y, width: 1080 * x, height: 1670 * y))
        return context.makeImage()
    }

    private static let teatime = guide("""
    M 429 305
    C 416 284 404 253 406 244 C 410 233 429 232 466 244
    Q 477 220 506 235 Q 514 212 534 224 Q 563 194 576 192 Q 592 185 598 232
    C 610 212 646 221 659 251 C 672 264 672 297 681 314
    Q 692 329 692 352 L 692 373
    Q 715 389 725 414 Q 742 446 728 465
    Q 721 473 705 479 Q 691 494 700 508
    Q 708 509 714 500 Q 709 522 691 523 Q 671 522 683 490
    L 675 491 L 674 524 C 697 537 696 579 692 618 L 689 658 L 718 636
    Q 724 596 760 552 Q 793 512 853 494 Q 886 486 883 499
    C 876 524 853 552 826 568 Q 793 595 832 579
    C 872 559 876 595 855 621 Q 836 646 802 660
    C 784 664 769 655 763 674 C 794 697 746 719 722 708 L 687 693
    L 682 702 Q 681 733 671 738 Q 659 745 632 742
    L 679 755 Q 703 750 717 772 Q 723 779 721 793
    Q 741 792 730 811 L 724 817 Q 733 836 706 846 L 695 848
    Q 691 860 662 868 L 647 865 Q 646 878 628 887
    L 624 891 Q 620 947 597 1000 L 602 1002 L 608 1002
    Q 589 1034 582 1065 Q 569 1114 569 1134
    Q 570 1141 578 1146 Q 639 1180 667 1259
    L 680 1276 Q 691 1247 699 1272 Q 708 1285 692 1293
    Q 701 1305 725 1316 L 738 1324 Q 769 1333 765 1389
    L 765 1432 Q 775 1452 759 1484 Q 743 1512 718 1514
    Q 681 1516 679 1489 L 684 1432 Q 646 1419 644 1394
    L 645 1360 Q 628 1330 621 1305 Q 573 1239 529 1197
    Q 542 1219 542 1300 Q 550 1304 548 1319 Q 555 1323 555 1341
    Q 556 1375 568 1395 Q 576 1406 575 1428 Q 595 1465 576 1491
    Q 578 1509 570 1514 Q 579 1526 575 1539 L 581 1574
    Q 598 1618 578 1628 Q 564 1635 530 1635 Q 491 1632 505 1583
    L 508 1573 L 512 1517 Q 482 1502 487 1472
    Q 489 1455 485 1442 Q 494 1410 483 1354
    L 483 1341 Q 473 1348 472 1317 Q 472 1306 483 1313
    Q 464 1245 463 1200 Q 446 1113 386 981 Q 384 970 395 976
    Q 381 948 382 881 Q 365 883 353 871 L 357 864
    Q 342 858 338 865 L 316 850 Q 311 857 291 822 L 290 813 L 304 808
    Q 296 802 291 785 L 298 784 Q 297 776 327 774
    Q 309 769 315 753 L 342 744 Q 348 735 385 733
    L 384 725 L 386 720 Q 372 696 400 701 Q 406 684 420 694
    L 439 673 L 449 638 Q 441 680 417 683 L 406 678
    Q 387 660 395 598 Q 385 597 386 584 Q 378 580 386 563
    L 378 565 L 375 558 L 355 554 L 355 542 Q 343 533 326 518
    Q 319 505 339 515 L 357 525 Q 349 510 356 502 Q 351 491 356 486
    L 318 451 L 314 452 L 306 462 L 313 435 L 318 439 L 328 421
    L 308 420 C 272 414 247 366 256 322 C 263 281 305 247 339 259
    C 378 263 394 315 379 378 L 383 381 Q 404 371 427 364
    Q 434 364 429 379 Q 438 385 459 390 L 451 374 L 442 365
    Q 427 378 431 347 L 442 335 Q 444 329 443 321
    Q 428 347 429 313 Z
    M 421 252 Q 437 252 448 257 Q 437 261 441 284 L 452 281 L 444 285 L 434 291 Q 422 268 421 252 Z
    M 551 239 Q 565 216 576 212 Q 580 216 580 255 L 569 246 L 560 244 L 554 245 Z
    M 677 321 Q 698 349 686 362 Q 682 357 677 321 Z
    M 670 488 L 679 483 Q 675 496 673 504 L 671 520 L 676 526 L 659 522 Q 668 518 661 507 L 659 499 L 665 501 Z
    M 430 402 Q 447 397 459 394 Q 456 413 446 423 L 437 409 L 432 408 Z
    M 463 396 L 471 404 L 465 435 L 453 439 L 447 426 Q 457 416 463 396 Z
    M 441 481 Q 474 502 445 535 L 419 532 L 422 518 L 428 522 L 435 511 Z
    M 474 495 Q 489 501 501 498 L 489 510 L 475 504 Z
    M 495 469 L 501 464 L 511 480 L 491 486 Z
    M 427 558 L 453 560 L 441 581 L 438 577 Z
    M 431 600 L 445 581 L 451 629 Z
    """)
}
