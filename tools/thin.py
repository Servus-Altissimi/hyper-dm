"""Takes triangles out of a mesh. Every corner that stays is one of the old ones, so its skin and bones stay right."""
import heapq

import numpy as np

# How much the edge of a surface and the seam of a skin count against leaving their line.
RIM, SEAM = 10.0, 2.0
# How much a change of shading counts.
SHADE = 0.002
# A triangle may turn this far (a cosine) before the change counts as a fold.
FOLD = 0.2


def cross(a, b):
    return a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]


def less(a, b):
    return a[0] - b[0], a[1] - b[1], a[2] - b[2]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def plane(normal, spot, weight):
    """The squared distance to a plane as ten numbers."""
    x, y, z = normal
    d = -dot(normal, spot)
    return [weight * n for n in (x * x, x * y, x * z, x * d, y * y, y * z, y * d, z * z, z * d, d * d)]


def error(q, spot):
    x, y, z = spot
    return (q[0] * x + 2 * (q[1] * y + q[2] * z + q[3])) * x + (q[4] * y + 2 * (q[5] * z + q[6])) * y + (q[7] * z + 2 * q[8]) * z + q[9]


class Net:
    def __init__(self, spots, normals, marks, faces, worth):
        ids = {}
        # Corners on one spot move together; those that also share a place on the skin are one corner.
        self.home = [ids.setdefault(tuple(np.round(p, 3)), len(ids)) for p in spots]
        self.spots = [None] * len(ids)
        for v, h in enumerate(self.home):
            self.spots[h] = tuple(map(float, spots[v]))
        same = {}
        twin = []
        for v, (h, mark) in enumerate(zip(self.home, marks)):
            # The two sides of cloth share their spots and their skin, but not their light.
            others = same.setdefault((h, *np.round(mark, 4)), [])
            other = next((o for o in others if normals[o] @ normals[v] > 0), v)
            if other == v:
                others.append(v)
            twin.append(other)
        self.normals = [(0.0, 0.0, 1.0)] * len(ids)
        self.worth = [0.0] * len(ids)
        for v, h in enumerate(self.home):
            self.normals[h], self.worth[h] = tuple(map(float, normals[v])), worth[v]
        self.faces = {}
        for face in faces:
            face = [twin[v] for v in face]
            if len({self.home[v] for v in face}) == 3:
                self.faces[len(self.faces)] = face
        self.around = [set() for _ in ids]
        self.q = [[0.0] * 10 for _ in ids]
        self.age = [0] * len(ids)
        edges = {}
        for f, face in self.faces.items():
            at = [self.home[v] for v in face]
            a, b, c = (self.spots[h] for h in at)
            normal = cross(less(b, a), less(c, a))
            size = dot(normal, normal) ** 0.5 or 1e-9
            normal = tuple(n / size for n in normal)
            for i, h in enumerate(at):
                self.around[h].add(f)
                self.add(h, plane(normal, a, size * worth[face[i]]))
                after = (i + 1) % 3
                edges.setdefault(tuple(sorted((h, at[after]))), []).append((tuple(sorted((face[i], face[after]))), normal, worth[face[i]]))
        for (a, b), sides in edges.items():
            seam = len({side[0] for side in sides}) > 1
            if len(sides) == 2 and not seam:
                continue
            way = less(self.spots[b], self.spots[a])
            length = dot(way, way) ** 0.5 or 1e-9
            for _, normal, value in sides:
                out = cross(tuple(w / length for w in way), normal)
                wall = plane(out, self.spots[a], length * length * value * (RIM if len(sides) == 1 else SEAM))
                self.add(a, wall)
                self.add(b, wall)
        self.heap = []
        for a, b in edges:
            self.push(a, b)
            self.push(b, a)

    def add(self, h, q):
        self.q[h] = [x + y for x, y in zip(self.q[h], q)]

    def push(self, a, b):
        way = less(self.spots[a], self.spots[b])
        turn = less(self.normals[a], self.normals[b])
        far = dot(way, way)
        cost = error(self.q[a], self.spots[b]) + error(self.q[b], self.spots[b]) + far * (1e-5 + SHADE * far * self.worth[a] * dot(turn, turn))
        heapq.heappush(self.heap, (cost, a, b, self.age[a], self.age[b]))

    def corners(self, a, b):
        """Which corner at b takes over from each corner at a, or None when the skin would tear."""
        swap = {}
        for f in self.around[a] & self.around[b]:
            face = self.faces[f]
            mine = next(v for v in face if self.home[v] == a)
            theirs = next(v for v in face if self.home[v] == b)
            if swap.setdefault(mine, theirs) != theirs:
                return None
        return swap if all(v in swap for f in self.around[a] for v in self.faces[f] if self.home[v] == a) else None

    def folds(self, a, b):
        to = self.spots[b]
        for f in self.around[a] - self.around[b]:
            old = [self.spots[self.home[v]] for v in self.faces[f]]
            new = [to if self.home[v] == a else self.spots[self.home[v]] for v in self.faces[f]]
            n, m = (cross(less(p[1], p[0]), less(p[2], p[0])) for p in (old, new))
            if dot(n, m) <= FOLD * (dot(n, n) * dot(m, m)) ** 0.5:
                return True
        return False

    def join(self, a, b, swap):
        for f in list(self.around[a]):
            face = self.faces[f]
            if f in self.around[b]:
                for v in face:
                    self.around[self.home[v]].discard(f)
                del self.faces[f]
                continue
            self.faces[f] = [swap[v] if self.home[v] == a else v for v in face]
            self.around[b].add(f)
        self.around[a] = set()
        self.add(b, self.q[a])
        self.age[a] += 1
        self.age[b] += 1
        for h in {self.home[v] for f in self.around[b] for v in self.faces[f]} - {b}:
            self.push(h, b)
            self.push(b, h)

    def thin(self, wanted):
        while len(self.faces) > wanted and self.heap:
            _, a, b, was_a, was_b = heapq.heappop(self.heap)
            if was_a != self.age[a] or was_b != self.age[b] or not self.around[a] or not self.around[b]:
                continue
            swap = self.corners(a, b)
            if swap and not self.folds(a, b):
                self.join(a, b, swap)
        return np.array(list(self.faces.values()))


def levels(spots, normals, marks, faces, worth, counts):
    """The faces at each number of triangles in counts, largest first. worth says how much each corner matters."""
    net = Net(spots, normals, marks, faces, worth)
    return [net.thin(count) for count in counts]
