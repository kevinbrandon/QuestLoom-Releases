import importlib.util
import struct
import unittest


@unittest.skipUnless(importlib.util.find_spec("numpy"), "The offline terrain compiler uses NumPy")
class GroundMapTests(unittest.TestCase):
    def test_surface_water_holes_slope_and_orientation(self):
        from scripts.build_ground_map import walk_mask

        def chunk(name, data):
            return name[::-1] + struct.pack("<I", len(data)) + data

        header = bytearray(128)
        struct.pack_into("<III", header, 0, 0x10000, 3, 5)
        header[20] = 1  # Hole at local 0,0.
        heights = [0] * 145
        heights[9 + 7] = 20  # Too steep at 7,0.
        terrain = chunk(b"MCNK", header + chunk(b"MCVT", struct.pack("<145f", *heights)))
        liquid = bytearray(256 * 12)
        struct.pack_into("<III", liquid, (5 * 16 + 3) * 12, len(liquid), 1, 0)
        liquid += struct.pack("<HHffBBBBII", 0, 0, 2, 2, 3, 6, 1, 1, 0, 0)
        mask = walk_mask(terrain + chunk(b"MH2O", liquid))
        self.assertEqual(len(mask), 2048)

        def walkable(x, y):
            return (mask[y * 16 + x // 8] >> (x % 8)) & 1

        for y in range(8):
            for x in range(8):
                self.assertEqual(bool(walkable(24 + x, 40 + y)), (x, y) not in ((0, 0), (7, 0), (3, 6)))
        self.assertFalse(walkable(40, 24))
        self.assertFalse(walkable(23, 40))

    def test_tile_run_length_encoding(self):
        from scripts.build_ground_map import pack_tile

        original = bytes(range(256)) * 2 + bytes(600) + bytes([0xA3]) * 152 + b'abbccc'
        encoded = pack_tile(original)
        decoded = bytearray()
        i = 0
        while i < len(encoded):
            control = encoded[i]
            count = (control & 127) + 1
            i += 1
            if control & 128:
                decoded.extend(encoded[i:i+1] * count)
                i += 1
            else:
                decoded.extend(encoded[i:i+count])
                i += count
        self.assertEqual(original, decoded)

    def test_road_layers_and_texture_orientation(self):
        from scripts.build_road_map import road_mask

        def chunk(name, data):
            return name[::-1] + struct.pack("<I", len(data)) + data

        layer = bytearray(64 * 64)
        for row in range(3 * 8, 4 * 8):
            layer[row * 64 + 16:row * 64 + 24] = bytes([255]) * 8
        material = chunk(b"MCLY", struct.pack("<8I", 0, 0, 0, 0, 1, 256, 0, 0))
        textures = chunk(b"MDID", struct.pack("<2I", 17, 23))
        blank, marked = chunk(b"MCNK", b""), chunk(b"MCNK", material + chunk(b"MCAL", layer))
        mask = road_mask(textures + blank * 81 + marked, {23}, True)
        self.assertEqual(len(mask), 2048)
        self.assertEqual(sum(byte.bit_count() for byte in mask), 1)
        self.assertEqual(mask[43 * 16 + 1], 1 << 2)
