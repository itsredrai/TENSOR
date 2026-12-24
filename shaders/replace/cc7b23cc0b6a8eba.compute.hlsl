// cc7b23cc0b6a8eba, compute: CS_ApplyAeroWakesToWindField_c3811a3f. For each cell of the wind field (groups of 4 x 4 x 4
// cells of a 3D texture, table 1 +0x40) the program goes through the wakes of what moves fast (records of 796 bytes,
// table 1 +0x20, their number in user data 6), adds up the air speeds of those whose box holds the cell and adds their
// mean to the cell, each part held within the largest speed. A cell in no box is not written.
//
// Where the time goes: into the box test, not into the wakes. A record is 18 words for it, which the console loads once
// a wave and the host once a lane, for every record in every group, near or far. Two changes:
//   - The group tests the records first, one a lane, and goes through those only whose box some cell of the group can lie
//     in. The middles of its cells are within 1.5 cells of the group's middle on each axis, so in the record's frame
//     within 1.5 cells times the sum of a row's parts; a record is left out where that range passes the box by more than
//     0.00001 of the places involved (float rounding is under a tenth of it), and never for a number that is not one. A
//     record that no cell of a wave lies in changes nothing in the console's code either.
//   - The words of the box test are loaded by five lanes, a row each, and handed round.
//
// The rest is the translation, statement by statement: a script turned its branches into nested ones and put a value
// that is used once into its use. A name v123 is the value %123 of the translation's text; it says nothing more, but
// the two can be laid side by side. Records are in the record's words (`record(v92 + bytes)`): 0 rotation, 36 middle,
// 48 and 60 the box's corners, 76 kind (4 a ball, 2 one piece of path, others a path of pieces from the last to the
// first), 80 falloff, 84 strength, 88 how many pieces, from 92 on 64 bytes a node: a frame with its middle, two radii,
// two speeds.
// `precise` keeps the translation's order of operations. The results equal it bit by bit in all but 0.3 % of the words
// (5 % in stretched boxes), which differ by rounding: the driver may join a product and a sum of the translation where
// it may not here. Half of these are off by less than a millionth of the cell's speed, nearly all by less than a
// ten-thousandth; where the last bit of a place in the world counts (a quarter of a millimetre 3 km out), by up to a
// thousandth. The field goes on from frame to frame, and the difference does not grow with it: 0.0001 m/s at most after
// 3,000 frames of wakes, carrying along and slowing down, at 10 m/s in the mean.
//
// Interface: the translation's. User data b0 space0, 8 dwords (4: table 0, 5: table 1, 6: how many records).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

uint in_range(uint at, uint shift) { return min(max(at, at + shift), 2147483584u); }
float word_of(ByteAddressBuffer records, uint shift, uint at) { return asfloat(records.Load(in_range(at, shift))); }
float4 row_of(ByteAddressBuffer records, uint shift, uint at) { return asfloat(records.Load4(in_range(at, shift))); }
#define record(at) word_of(records, shift, at)
#define record4(at) row_of(records, shift, at)

[WaveSize(32)]
[numthreads(4, 4, 4)]
void main(uint3 thread : SV_GroupThreadID, uint3 group : SV_GroupID) {
    uint4 v3 = ud[1u];
    uint v8 = v3.x;
    uint v15 = v3.y;
    uint v17 = (group.x << 2u) + thread.x;
    uint v19 = (group.y << 2u) + thread.y;
    uint v21 = (group.z << 2u) + thread.z;
    uint v22 = v3.z;                                        // how many records
    precise float v2831;
    uint v2832;
    precise float v2833;
    precise float v2834;
    if (v22 == 0u) {
        v2831 = 0.0;
        v2832 = 0u;
        v2833 = 0.0;
        v2834 = 0.0;
    } else {
        uint v27 = table_lists.Load(((v8 >> 5u) << 2u));
        uint v28 = v27;
        bool v29 = int(v28) < int(0u);
        ByteAddressBuffer h33 = ResourceDescriptorHeap[min(select(v29, HEAP_VIEW_SLOT, v28), NULL_SLOT)];
        uint v36 = view_shifts.Load((min(v28, 2097151u) << 2u));
        uint4 v39 = uint4(table_lists.Load2(((v15 >> 5u) << 2u)), 0, 0);
        uint v40 = v39.x;
        bool v41 = int(v40) < int(0u);
        ByteAddressBuffer h46 = ResourceDescriptorHeap[min(select(v41, HEAP_VIEW_SLOT, v40), NULL_SLOT)];
        uint v49 = view_shifts.Load((min(v40, 2097151u) << 2u));
        uint v51 = select(v41, (v40 << 4u), v49);
        float4 v53 = float4(asfloat(h46.Load3((120u + v51))), 0);
        precise float v58 = asfloat(h46.Load((168u + v51)));
        precise float v59 = v58;
        precise float v66 = mad(v59, (0.5 + float(v17)), v53.x);
        precise float v67 = mad(v59, (0.5 + float(v19)), v53.y);
        precise float v68 = mad(v59, (0.5 + float(v21)), v53.z);
        uint v69 = v39.y;
        bool v70 = int(v69) < int(0u);
        ByteAddressBuffer records = ResourceDescriptorHeap[min(select(v70, HEAP_VIEW_SLOT, v69), NULL_SLOT)];
        uint v78 = view_shifts.Load((min(v69, 2097151u) << 2u));
        uint shift = select(v70, (v69 << 4u), v78);
        precise float v87 = 0.0, v86 = 0.0, v84 = 0.0;      // the sum of the wakes' air speeds, x y z
        uint v85 = 0u;                                      // how many wakes hold this cell
        uint v88 = 0u, v89 = 0u, v90 = 0u, v91 = 0u;        // what the console's registers keep from record to record

        // The group's first test: a record a lane, 32 at a time. `far` where no cell of the group can lie in its box.
        // One record alone is not worth it.
        uint count = min(v22, 4096u);
        float3 middle = mad(v59, float3(group * 4u) + 2.0, v53.xyz);
        float spread = abs(v59) * 1.5;
        for (uint many = 0u; many < count; many += 32u) {
            uint mine = many + WaveGetLaneIndex();
            bool far = false;
            if (count > 1u && mine < count) {
                float4 w0 = record4(mine * 796u), w1 = record4(mine * 796u + 16u), w2 = record4(mine * 796u + 32u);
                float4 w3 = record4(mine * 796u + 48u), w4 = record4(mine * 796u + 64u);
                float3 r0 = w0.xyz, r1 = float3(w0.w, w1.xy), r2 = float3(w1.zw, w2.x), from = w2.yzw, low = w3.xyz, high = float3(w3.w, w4.xy);
                float3 off = middle - from, size = abs(middle) + abs(from) + spread;
                float3 at = r0 * off.x + r1 * off.y + r2 * off.z;
                float3 reach = (abs(r0) + abs(r1) + abs(r2)) * (spread + 0.00001 * (size.x + size.y + size.z));
                far = any(at - reach > high) || any(at + reach < low);
            }
            uint left = ~WaveActiveBallot(far).x;
            if (count - many < 32u) left &= (1u << (count - many)) - 1u;
            while (left != 0u) {
                uint v83 = many + firstbitlow(left);
                left &= left - 1u;
                uint v92 = v83 * 796u;
                // the words of the box test: a row a lane, handed round (every lane would load all of them otherwise)
                float4 row = 0.0;
                if (WaveGetLaneIndex() < 5u) row = record4(v92 + WaveGetLaneIndex() * 16u);
                float4 row0 = WaveReadLaneAt(row, 0u), row1 = WaveReadLaneAt(row, 1u), row2 = WaveReadLaneAt(row, 2u);
                float4 row3 = WaveReadLaneAt(row, 3u), row4 = WaveReadLaneAt(row, 4u);
                precise float v182 = v66 - row2.y;
                precise float v183 = v67 - row2.z;
                precise float v185 = v68 - row2.w;
                uint v191 = asuint(row4.w);
                precise float v198 = mad(row1.z, v185, mad(row0.w, v183, (row0.x * v182)));
                precise float v199 = mad(row1.w, v185, (mad(row1.x, v183, (row0.y * v182))));
                precise float v200 = mad(row2.x, v185, (mad(row1.y, v183, (row0.z * v182))));
                uint v234;
                if (select(((row4.y >= v200) & (row4.x >= v199)), (!(row3.w >= v198)), true)) {
                    v234 = 0u;
                } else {
                    v234 = select(((row3.z <= v200) & ((row3.y <= v199) & (row3.x <= v198))), 4294967295u, 0u);
                }
                uint v2787;
                uint v2788;
                uint v2789;
                uint v2790;
                precise float v2791;
                precise float v2792;
                precise float v2793;
                uint v2794;
                if (4294967295u == v234) {
                    precise float v244 = record((v92 + 80u));
                    precise float v250 = record((v92 + 84u));
                    if (v191 != 4u) {
                        uint v417 = asuint(record((v92 + 88u)));
                        if (v191 != 2u) {
                            uint v1508 = v417 + 4294967295u;
                            if (int(v1508) < int(0u)) {
                                v2787 = v88;
                                v2788 = v89;
                                v2789 = v90;
                                v2790 = v91;
                                v2791 = 0.0;
                                v2792 = 0.0;
                                v2793 = 0.0;
                                v2794 = 0u;
                            } else {
                                uint v1513 = WaveReadLaneFirst(asuint((0.785398185 * v250)));
                                bool v1514 = v191 != 0u;
                                bool v1515 = v191 != 1u;
                                bool v1518 = (v191 != 5u) & (v191 != 3u);
                                precise float v1519 = asfloat(v1513);
                                uint v1521;
                                uint v1522;
                                uint v1523;
                                uint v1524;
                                precise float v1525;
                                precise float v1526;
                                precise float v1527;
                                uint v1528;
                                v1521 = 0u;
                                v1522 = v1508;
                                v1523 = v88;
                                v1524 = v89;
                                v1525 = 0.0;
                                v1526 = 0.0;
                                v1527 = 0.0;
                                v1528 = 0u;
                                uint v2776;
                                uint v2777;
                                uint v2778;
                                uint v2779;
                                precise float v2780;
                                precise float v2781;
                                precise float v2782;
                                uint v2783;
                                for (;;) {
                                    uint v1529 = v1522 << 6u;
                                    precise float v1538 = record((v92 + (v1529 + 184u)));
                                    precise float v1545 = record((v92 + (v1529 + 120u)));
                                    precise float v1551 = record((v92 + (v1529 + 168u)));
                                    precise float v1558 = record((v92 + (v1529 + 104u)));
                                    precise float v1566 = record((v92 + (v1529 + 200u)));
                                    precise float v1571 = record((v92 + (v1529 + 136u)));
                                    precise float v1572 = v1538 - v1545;
                                    precise float v1573 = v1551 - v1558;
                                    precise float v1575 = v1566 - v1571;
                                    precise float v1577 = mad(v1575, v1575, mad(v1573, v1573, (v1572 * v1572)));
                                    uint v2757;
                                    uint v2758;
                                    precise float v2759;
                                    precise float v2760;
                                    precise float v2761;
                                    uint v2762;
                                    uint v2763;
                                    if (0.100000001 > v1577) {
                                        v2757 = v1523;
                                        v2758 = v1524;
                                        v2759 = v1525;
                                        v2760 = v1526;
                                        v2761 = v1527;
                                        v2762 = 0u;
                                        v2763 = v1528;
                                    } else {
                                        precise float v1580 = rsqrt(v1577);
                                        precise float v1581 = v1538 + v1545;
                                        precise float v1582 = v1551 + v1558;
                                        uint v1584 = v92 + (v1529 + 108u);
                                        precise float v1591 = record(v1584);
                                        precise float v1597 = record((v1584 + 4u));
                                        precise float v1603 = record((v1584 + 8u));
                                        precise float v1609 = record((v1584 + 12u));
                                        precise float v1611 = 0.5 * v1581;
                                        bool v1613 = v1580 == 0.0;
                                        precise float v1628 = v1566 + v1571;
                                        uint v1629 = v92 + (v1529 + 92u);
                                        uint v1630 = WaveReadLaneFirst((asuint(select((v1613 | (v1572 == 0.0)), 0.0, (v1580 * v1572)))));
                                        uint v1631 = WaveReadLaneFirst((asuint(select((v1613 | (v1573 == 0.0)), 0.0, (v1580 * v1573)))));
                                        uint v1634 = WaveReadLaneFirst((asuint(select((v1613 | (v1575 == 0.0)), 0.0, (v1580 * v1575)))));
                                        precise float v1637 = asfloat(v1630);
                                        precise float v1639 = asfloat(v1631);
                                        precise float v1645 = record(v1629);
                                        precise float v1651 = record((v1629 + 4u));
                                        precise float v1657 = record((v1629 + 8u));
                                        precise float v1663 = record((v1629 + 12u));
                                        precise float v1664 = mad(v1639, mad(v1582, 0.5, (-v1558)), (v1637 * mad(v1581, 0.5, (-v1545))));
                                        precise float v1665 = mad(v1637, v1637, (v1639 * v1639));
                                        precise float v1666 = asfloat(v1634);
                                        precise float v1668 = rsqrt(v1665);
                                        bool v1670 = 0.00100000005 < v1665;
                                        precise float v1671 = select((0.0 <= mad(v1666, mad(v1628, 0.5, (-v1571)), v1664)), 1.0, -1.0);
                                        precise float v1672 = v1603 * v1671;
                                        precise float v1673 = v1591 * v1671;
                                        precise float v1674 = v1597 * v1671;
                                        precise float v1678 = mad(v1673, v1666, (-(v1639 * v1672)));
                                        precise float v1681 = mad(v1672, v1637, (-(v1666 * v1674)));
                                        bool v1683 = v1637 == 0.0;
                                        bool v1684 = v1668 == 0.0;
                                        precise float v1687 = -v1639;
                                        precise float v1694 = mad(v1674, v1639, (-(v1637 * v1673)));
                                        precise float v1695 = 0.5 * v1582;
                                        precise float v1697 = 0.5 * v1628;
                                        precise float v1698 = select(v1670, select((v1683 | v1684), 0.0, (v1637 * v1668)), 1.0);
                                        precise float v1700 = v1666 * (-v1698);
                                        precise float v1701 = select(v1670, select((v1684 | (v1687 == 0.0)), 0.0, (v1668 * v1687)), 0.0);
                                        precise float v1703 = mad(v1694, v1694, mad(v1681, v1681, (v1678 * v1678)));
                                        precise float v1704 = v1666 * v1701;
                                        precise float v1706 = mad(v1698, v1637, (-(v1639 * v1701)));
                                        precise float v1725;
                                        precise float v1726;
                                        precise float v1727;
                                        if (0.00100000005 >= v1703) {
                                            v1725 = v1657;
                                            v1726 = v1651;
                                            v1727 = v1645;
                                        } else {
                                            precise float v1709 = rsqrt(v1703);
                                            bool v1711 = v1709 == 0.0;
                                            v1725 = select((v1711 | (v1694 == 0.0)), 0.0, (v1709 * v1694));
                                            v1726 = select((v1711 | (v1678 == 0.0)), 0.0, (v1709 * v1678));
                                            v1727 = select((v1711 | (v1681 == 0.0)), 0.0, (v1709 * v1681));
                                        }
                                        uint v1730 = v92 + (v1529 + 124u);
                                        uint v1731 = v1529 + 156u;
                                        precise float v1736 = record(v1730);
                                        precise float v1742 = record((v1730 + 4u));
                                        precise float v1748 = record((v1730 + 8u));
                                        precise float v1754 = record((v1730 + 12u));
                                        precise float v1756 = mad(v1657, v1725, mad(v1651, v1726, (v1645 * v1727)));
                                        precise float v1757 = 1.0 / v1756;
                                        bool v1758 = 0.0 > v1756;
                                        precise float v1761 = mad(v1748, v1725, mad(v1742, v1726, (v1736 * v1727)));
                                        precise float v1766 = select(((v1761 == 0.0) | (v1757 == 0.0)), 0.0, (v1761 * v1757));
                                        bool v1768 = 0.0 > v1761;
                                        precise float v1769 = abs(v1766);
                                        bool v1773 = !(v1769 <= 1.0);
                                        precise float v1776 = asfloat(select(v1773, asuint((1.0 / v1769)), (2147483647u & asuint(v1766))));
                                        precise float v1777 = v1776 * v1776;
                                        precise float v1779 = mad(mad(0.0208350997, v1777, -0.0851330012), v1777, 0.180141002);
                                        precise float v1781 = mad(mad(v1779, v1777, -0.330299497), v1777, 0.999866009);
                                        bool v1785 = 0.0 <= v1761;
                                        precise float v1786 = select(v1773, mad((-v1776), v1781, 1.57079637), (v1776 * v1781));
                                        precise float v1788 = select((!(0.0 <= v1766)), (-v1786), v1786);
                                        bool v1789 = 0.0 == v1756;
                                        precise float v1793 = select((v1785 & v1758), (3.14159274 + v1788), v1788);
                                        precise float v1796 = -1.57079637 - select((v1768 & v1758), (-3.14159274 + v1788), v1793);
                                        precise float v1800 = select((v1789 & v1785), -3.14159274, select((v1789 & v1768), 0.0, v1796));
                                        uint v1802 = v92 + (v1529 + 140u);
                                        precise float v1808 = record(v1802);
                                        precise float v1814 = record((v1802 + 4u));
                                        precise float v1817 = mad(0.0795774683, v1800, (-trunc((0.0795774683 * v1800))));
                                        precise float v1820 = (v1817 - round(v1817)) * 6.28318548;
                                        precise float v1821 = sin(v1820);
                                        precise float v1822 = cos(v1820);
                                        bool v1826 = (v1808 < v1814) | (v1808 > v1814);
                                        precise float v1827 = v1591 * v1821;
                                        precise float v1828 = v1597 * v1821;
                                        precise float v1829 = v1603 * v1821;
                                        precise float v1839 = mad(v1651, v1822, mad(v1829, v1645, (-(v1657 * v1827))));
                                        precise float v1840 = mad(v1657, v1822, mad(v1827, v1651, (-(v1645 * v1828))));
                                        precise float v1841 = mad(v1645, v1822, mad(v1828, v1657, (-(v1651 * v1829))));
                                        precise float v1847 = mad(2.0, mad(v1840, v1828, (-(v1839 * v1829))), v1645);
                                        precise float v1852 = mad(2.0, mad(v1841, v1829, (-(v1840 * v1827))), v1651);
                                        precise float v1853 = mad(2.0, mad(v1839, v1827, (-(v1841 * v1828))), v1657);
                                        precise float v1877;
                                        if (v1808 == v1814) {
                                            v1877 = v1808;
                                        } else {
                                            precise float v1858 = mad(v1800, 0.159154937, (-trunc((0.159154937 * v1800))));
                                            precise float v1861 = (v1858 - round(v1858)) * 6.28318548;
                                            precise float v1864 = v1814 * cos(v1861);
                                            precise float v1865 = v1808 * sin(v1861);
                                            precise float v1868 = rsqrt(mad(v1865, v1865, (v1864 * v1864)));
                                            precise float v1869 = v1814 * v1808;
                                            v1877 = select(((v1869 == 0.0) | (v1868 == 0.0)), 0.0, (v1869 * v1868));
                                        }
                                        uint v1882 = v92 + (v1529 + 172u);
                                        precise float v1888 = record(v1882);
                                        precise float v1894 = record((v1882 + 4u));
                                        precise float v1900 = record((v1882 + 8u));
                                        precise float v1906 = record((v1882 + 12u));
                                        uint v1908 = v92 + v1731;
                                        precise float v1915 = record(v1908);
                                        precise float v1921 = record((v1908 + 4u));
                                        precise float v1927 = record((v1908 + 8u));
                                        precise float v1933 = record((v1908 + 12u));
                                        bool v1938 = 0.0 <= (mad(v1666, (v1697 - v1566), mad(v1639, (v1695 - v1551), (v1637 * (v1611 - v1538)))));
                                        precise float v1939 = mad(v1639, mad(v1877, v1847, (v1663 - v1695)), (v1637 * mad(v1877, v1852, (v1609 - v1611))));
                                        precise float v1940 = select(v1938, 1.0, -1.0);
                                        precise float v1941 = v1900 * v1940;
                                        precise float v1942 = v1888 * v1940;
                                        precise float v1943 = v1894 * v1940;
                                        precise float v1948 = mad(v1942, v1666, (-(v1639 * v1941)));
                                        precise float v1950 = mad(v1943, v1639, (-(v1637 * v1942)));
                                        precise float v1952 = mad(v1941, v1637, (-(v1666 * v1943)));
                                        precise float v1957 = mad(v1666, mad(v1877, v1853, (v1754 - v1697)), v1939);
                                        precise float v1958 = mad(v1950, v1950, mad(v1952, v1952, (v1948 * v1948)));
                                        precise float v1977;
                                        precise float v1978;
                                        precise float v1979;
                                        if (0.00100000005 >= v1958) {
                                            v1977 = v1927;
                                            v1978 = v1921;
                                            v1979 = v1915;
                                        } else {
                                            precise float v1961 = rsqrt(v1958);
                                            bool v1963 = v1961 == 0.0;
                                            v1977 = select((v1963 | (v1950 == 0.0)), 0.0, (v1961 * v1950));
                                            v1978 = select((v1963 | (v1948 == 0.0)), 0.0, (v1961 * v1948));
                                            v1979 = select((v1963 | (v1952 == 0.0)), 0.0, (v1961 * v1952));
                                        }
                                        uint v1982 = v92 + (v1529 + 188u);
                                        precise float v1987 = record(v1982);
                                        precise float v1993 = record((v1982 + 4u));
                                        precise float v1999 = record((v1982 + 8u));
                                        precise float v2005 = record((v1982 + 12u));
                                        precise float v2007 = mad(v1927, v1977, mad(v1921, v1978, (v1915 * v1979)));
                                        precise float v2008 = 1.0 / v2007;
                                        bool v2009 = 0.0 > v2007;
                                        precise float v2012 = mad(v1999, v1977, mad(v1993, v1978, (v1987 * v1979)));
                                        precise float v2017 = select(((v2012 == 0.0) | (v2008 == 0.0)), 0.0, (v2012 * v2008));
                                        bool v2019 = 0.0 > v2012;
                                        precise float v2020 = abs(v2017);
                                        bool v2024 = !(v2020 <= 1.0);
                                        precise float v2027 = asfloat(select(v2024, asuint((1.0 / v2020)), (2147483647u & asuint(v2017))));
                                        precise float v2028 = v2027 * v2027;
                                        precise float v2030 = mad(mad(0.0208350997, v2028, -0.0851330012), v2028, 0.180141002);
                                        precise float v2032 = mad(mad(v2030, v2028, -0.330299497), v2028, 0.999866009);
                                        bool v2036 = 0.0 <= v2012;
                                        precise float v2037 = select(v2024, mad((-v2027), v2032, 1.57079637), (v2027 * v2032));
                                        precise float v2039 = select((!(0.0 <= v2017)), (-v2037), v2037);
                                        bool v2040 = 0.0 == v2007;
                                        precise float v2044 = select((v2036 & v2009), (3.14159274 + v2039), v2039);
                                        precise float v2047 = -1.57079637 - select((v2019 & v2009), (-3.14159274 + v2039), v2044);
                                        precise float v2051 = select((v2040 & v2036), -3.14159274, select((v2040 & v2019), 0.0, v2047));
                                        uint v2053 = v92 + (v1529 + 204u);
                                        precise float v2059 = record(v2053);
                                        precise float v2065 = record((v2053 + 4u));
                                        precise float v2068 = mad(0.0795774683, v2051, (-trunc((0.0795774683 * v2051))));
                                        precise float v2071 = (v2068 - round(v2068)) * 6.28318548;
                                        precise float v2072 = sin(v2071);
                                        precise float v2073 = cos(v2071);
                                        bool v2077 = (v2059 < v2065) | (v2059 > v2065);
                                        precise float v2078 = v1888 * v2072;
                                        precise float v2079 = v1894 * v2072;
                                        precise float v2080 = v1900 * v2072;
                                        precise float v2090 = mad(v1921, v2073, mad(v2080, v1915, (-(v1927 * v2078))));
                                        precise float v2091 = mad(v1927, v2073, mad(v2078, v1921, (-(v1915 * v2079))));
                                        precise float v2092 = mad(v1915, v2073, mad(v2079, v1927, (-(v1921 * v2080))));
                                        precise float v2102 = mad(2.0, mad(v2091, v2079, (-(v2090 * v2080))), v1915);
                                        uint v2103 = asuint(v2102);
                                        precise float v2104 = mad(2.0, mad(v2092, v2080, (-(v2091 * v2078))), v1921);
                                        precise float v2105 = mad(2.0, mad(v2090, v2078, (-(v2092 * v2079))), v1927);
                                        precise float v2129;
                                        if (v2059 == v2065) {
                                            v2129 = v2059;
                                        } else {
                                            precise float v2110 = mad(v2051, 0.159154937, (-trunc((0.159154937 * v2051))));
                                            precise float v2113 = (v2110 - round(v2110)) * 6.28318548;
                                            precise float v2116 = v2065 * cos(v2113);
                                            precise float v2117 = v2059 * sin(v2113);
                                            precise float v2120 = rsqrt(mad(v2117, v2117, (v2116 * v2116)));
                                            precise float v2121 = v2065 * v2059;
                                            v2129 = select(((v2121 == 0.0) | (v2120 == 0.0)), 0.0, (v2121 * v2120));
                                        }
                                        precise float v2137 = mad(v1639, mad(v2129, v2102, (v1933 - v1695)), (v1637 * mad(v2129, v2104, (v1906 - v1611))));
                                        precise float v2138 = mad(v1666, mad(v2129, v2105, (v2005 - v1697)), v2137);
                                        precise float v2139 = v1957 - v2138;
                                        precise float v2140 = v2138 + v1957;
                                        precise float v2142 = v1637 * v2139;
                                        precise float v2143 = v1639 * v2139;
                                        precise float v2144 = v1666 * v2139;
                                        precise float v2146 = mad(v2140, v1637, v1581) * 0.5;
                                        precise float v2148 = mad(v2140, v1639, v1582) * 0.5;
                                        precise float v2152 = mad(v2140, v1666, v1628) * 0.5;
                                        precise float v2156 = sqrt(mad(v2144, v2144, mad(v2143, v2143, (v2142 * v2142))));
                                        precise float v2158 = 0.5 * v2156;
                                        precise float v2160 = mad(v1666, v2152, mad(v1639, v2148, (v1637 * v2146)));
                                        precise float v2161 = mad(v1666, v68, mad(v1637, v67, (v1639 * v66))) - v2160;
                                        uint v2748;
                                        uint v2749;
                                        precise float v2750;
                                        precise float v2751;
                                        precise float v2752;
                                        uint v2753;
                                        uint v2754;
                                        if (abs(v2161) <= v2158) {
                                            precise float v2171 = -v2161;
                                            precise float v2172 = mad(v2171, v1637, (v67 - v2146));
                                            precise float v2177 = mad(v2171, v1639, (v66 - v2148));
                                            precise float v2180 = mad(v1706, v68, mad(v1700, v67, (v1704 * v66)));
                                            precise float v2183 = mad(v2171, v1666, (v68 - v2152));
                                            precise float v2185 = v2180 - mad(v1706, v2152, mad(v1704, v2148, (v1700 * v2146)));
                                            precise float v2186 = mad(v1701, v67, (mad(v1698, v66, (-mad(v1698, v2148, (v1701 * v2146))))));
                                            precise float v2187 = mad(v2183, v2183, mad(v2177, v2177, (v2172 * v2172)));
                                            bool v2188 = 0.00100000005 < v2187;
                                            precise float v2189 = rsqrt(v2187);
                                            bool v2192 = select(v2188, v2189, 0.0) == 0.0;
                                            precise float v2196 = select(v2188, select((v2192 | (v2177 == 0.0)), 0.0, (v2189 * v2177)), v1698);
                                            precise float v2201 = select(v2188, select((v2192 | (v2172 == 0.0)), 0.0, (v2189 * v2172)), v1701);
                                            precise float v2206 = select(v2188, select((v2192 | (v2183 == 0.0)), 0.0, (v2189 * v2183)), 0.0);
                                            precise float v2211 = mad(v1657, v2206, mad(v1651, v2201, (v1645 * v2196)));
                                            precise float v2212 = mad(v1748, v2206, mad(v1742, v2201, (v1736 * v2196)));
                                            precise float v2213 = 1.0 / v2211;
                                            bool v2214 = 0.0 > v2211;
                                            precise float v2219 = select(((v2212 == 0.0) | (v2213 == 0.0)), 0.0, (v2212 * v2213));
                                            precise float v2221 = abs(v2219);
                                            bool v2225 = !(v2221 <= 1.0);
                                            precise float v2227 = asfloat(select(v2225, asuint((1.0 / v2221)), (2147483647u & asuint(v2219))));
                                            precise float v2228 = v2227 * v2227;
                                            precise float v2230 = mad(mad(0.0208350997, v2228, -0.0851330012), v2228, 0.180141002);
                                            precise float v2232 = mad(mad(v2230, v2228, -0.330299497), v2228, 0.999866009);
                                            precise float v2237 = select(v2225, mad((-v2227), v2232, 1.57079637), (v2227 * v2232));
                                            precise float v2239 = select((!(0.0 <= v2219)), (-v2237), v2237);
                                            bool v2240 = 0.0 <= v2212;
                                            bool v2244 = 0.0 > v2212;
                                            precise float v2245 = -3.14159274 + v2239;
                                            precise float v2247 = select((v2244 & v2214), v2245, select((v2240 & v2214), (3.14159274 + v2239), v2239));
                                            bool v2248 = 0.0 == v2211;
                                            bool v2251 = v2248 & v2240;
                                            precise float v2252 = select(v2251, 1.57079637, select((v2248 & v2244), -1.57079637, v2247));
                                            precise float v2256 = mad(-0.0795774683, v2252, (-trunc((-0.0795774683 * v2252))));
                                            precise float v2259 = (v2256 - round(v2256)) * 6.28318548;
                                            precise float v2260 = sin(v2259);
                                            precise float v2261 = cos(v2259);
                                            precise float v2262 = v1591 * v2260;
                                            precise float v2263 = v1603 * v2260;
                                            precise float v2264 = v1597 * v2260;
                                            precise float v2274 = mad(v1651, v2261, mad(v2263, v1645, (-(v1657 * v2262))));
                                            precise float v2275 = mad(v1645, v2261, mad(v2264, v1657, (-(v1651 * v2263))));
                                            precise float v2276 = mad(v1657, v2261, mad(v2262, v1651, (-(v1645 * v2264))));
                                            precise float v2282 = mad(2.0, mad(v2275, v2263, (-(v2276 * v2262))), v1651);
                                            precise float v2287 = mad(2.0, mad(v2274, v2262, (-(v2275 * v2264))), v1657);
                                            precise float v2288 = mad(2.0, mad(v2276, v2264, (-(v2274 * v2263))), v1645);
                                            precise float v2312;
                                            if (v1826) {
                                                precise float v2294 = mad(v2252, -0.159154937, (-trunc((v2252 * -0.159154937))));
                                                precise float v2297 = (v2294 - round(v2294)) * 6.28318548;
                                                precise float v2300 = v1814 * cos(v2297);
                                                precise float v2301 = v1808 * sin(v2297);
                                                precise float v2304 = rsqrt(mad(v2301, v2301, (v2300 * v2300)));
                                                precise float v2305 = v1814 * v1808;
                                                v2312 = select(((v2305 == 0.0) | (v2304 == 0.0)), 0.0, (v2305 * v2304));
                                            } else {
                                                v2312 = v1808;
                                            }
                                            precise float v2313 = v2312 * v2282;
                                            precise float v2314 = v2312 * v2287;
                                            precise float v2317 = v2312 * v2288;
                                            precise float v2320 = mad(v1927, v2206, mad(v1921, v2201, (v1915 * v2196)));
                                            precise float v2321 = mad(v1999, v2206, mad(v1993, v2201, (v1987 * v2196)));
                                            precise float v2322 = 1.0 / v2320;
                                            bool v2323 = 0.0 > v2320;
                                            bool v2324 = 0.0 <= v2321;
                                            bool v2325 = 0.0 > v2321;
                                            precise float v2330 = select(((v2321 == 0.0) | (v2322 == 0.0)), 0.0, (v2321 * v2322));
                                            precise float v2332 = abs(v2330);
                                            bool v2336 = !(v2332 <= 1.0);
                                            precise float v2338 = asfloat(select(v2336, asuint((1.0 / v2332)), (2147483647u & asuint(v2330))));
                                            precise float v2339 = v2338 * v2338;
                                            precise float v2341 = mad(mad(0.0208350997, v2339, -0.0851330012), v2339, 0.180141002);
                                            precise float v2343 = mad(mad(v2341, v2339, -0.330299497), v2339, 0.999866009);
                                            precise float v2348 = select(v2336, mad((-v2338), v2343, 1.57079637), (v2338 * v2343));
                                            precise float v2350 = select((!(0.0 <= v2330)), (-v2348), v2348);
                                            bool v2351 = 0.0 == v2320;
                                            precise float v2355 = select((v2324 & v2323), (3.14159274 + v2350), v2350);
                                            precise float v2357 = select((v2325 & v2323), (-3.14159274 + v2350), v2355);
                                            bool v2360 = v2351 & v2324;
                                            precise float v2361 = select(v2360, 1.57079637, select((v2351 & v2325), -1.57079637, v2357));
                                            precise float v2365 = mad(-0.0795774683, v2361, (-trunc((-0.0795774683 * v2361))));
                                            precise float v2368 = (v2365 - round(v2365)) * 6.28318548;
                                            precise float v2369 = sin(v2368);
                                            precise float v2370 = cos(v2368);
                                            precise float v2371 = v1888 * v2369;
                                            precise float v2372 = v1894 * v2369;
                                            precise float v2373 = v1900 * v2369;
                                            precise float v2383 = mad(v1921, v2370, mad(v2373, v1915, (-(v1927 * v2371))));
                                            precise float v2384 = mad(v1927, v2370, mad(v2371, v1921, (-(v1915 * v2372))));
                                            precise float v2385 = mad(v1915, v2370, mad(v2372, v1927, (-(v1921 * v2373))));
                                            precise float v2395 = mad(2.0, mad(v2384, v2372, (-(v2383 * v2373))), v1915);
                                            precise float v2396 = mad(2.0, mad(v2383, v2371, (-(v2385 * v2372))), v1927);
                                            precise float v2397 = mad(2.0, mad(v2385, v2373, (-(v2384 * v2371))), v1921);
                                            precise float v2421;
                                            if (v2077) {
                                                precise float v2403 = mad(v2361, -0.159154937, (-trunc((v2361 * -0.159154937))));
                                                precise float v2406 = (v2403 - round(v2403)) * 6.28318548;
                                                precise float v2409 = v2065 * cos(v2406);
                                                precise float v2410 = v2059 * sin(v2406);
                                                precise float v2413 = rsqrt(mad(v2410, v2410, (v2409 * v2409)));
                                                precise float v2414 = v2065 * v2059;
                                                v2421 = select(((v2414 == 0.0) | (v2413 == 0.0)), 0.0, (v2414 * v2413));
                                            } else {
                                                v2421 = v2059;
                                            }
                                            precise float v2424 = -v2421;
                                            precise float v2433 = v1558 + mad(-v2312, v2288, (-v1663));
                                            precise float v2434 = v1551 + mad(v2424, v2395, (-v1933));
                                            precise float v2437 = v1545 + mad(-v2312, v2282, (-v1609));
                                            precise float v2438 = v1538 + mad(v2424, v2397, (-v1906));
                                            uint v2439 = asuint(v2438);
                                            precise float v2442 = v1571 + mad(-v2312, v2287, (-v1754));
                                            precise float v2443 = v1566 + mad(v2424, v2396, (-v2005));
                                            precise float v2447 = 1.0 / v2156;
                                            precise float v2452 = v2161 + v2158;
                                            precise float v2453 = sqrt(mad(v2185, v2185, (v2186 * v2186)));
                                            precise float v2459 = sqrt(mad(v2442, v2442, mad(v2437, v2437, (v2433 * v2433))));
                                            precise float v2462 = select((0.0 < v2156), select(((v2452 == 0.0) | (v2447 == 0.0)), 0.0, (v2452 * v2447)), 0.0);
                                            precise float v2463 = mad(v2462, ((sqrt(mad(v2443, v2443, mad(v2438, v2438, (v2434 * v2434))))) - v2459), v2459);
                                            if (v2453 <= v2463) {
                                                precise float v2468 = v67 - v1545;
                                                uint v2469 = asuint(v2468);
                                                precise float v2471 = v66 - v1558;
                                                precise float v2476 = v68 - v1571;
                                                precise float v2478 = mad(v1666, (v2152 - v1571), mad(v1639, (v2148 - v1558), (v1637 * (v2146 - v1545))));
                                                precise float v2479 = mad(v1666, v2476, mad(v1639, v2471, (v1637 * v2468)));
                                                precise float v2482 = v2158 - abs(v2478);
                                                uint v2483 = asuint(v2482);
                                                uint v2484 = 2147483647u & asuint(v2479);
                                                bool v2486 = abs(v2479) < v2482;
                                                uint v2500;
                                                uint v2501;
                                                if (v2486) {
                                                    precise float v2490 = select((0.0 <= v2478), 1.0, -1.0);
                                                    precise float v2496 = mad(v2476, (v1603 * v2490), mad(v2471, (v1591 * v2490), (v2468 * (v1597 * v2490))));
                                                    v2500 = 4294967295u;
                                                    v2501 = select((0.0 <= v2496), 1u, 0u);
                                                } else {
                                                    v2500 = v1524;
                                                    v2501 = v2469;
                                                }
                                                uint v2504 = select((0u != select(v2486, v2501, 1u)), 0u, v2500);
                                                if (4294967295u == v2504) {
                                                    v2748 = v1523;
                                                    v2749 = v2504;
                                                    v2750 = v1525;
                                                    v2751 = v1526;
                                                    v2752 = v1527;
                                                    v2753 = 0u;
                                                    v2754 = v2483;
                                                } else {
                                                    precise float v2509 = v67 - v1538;
                                                    precise float v2511 = v66 - v1551;
                                                    uint v2512 = asuint(v2511);
                                                    precise float v2514 = v68 - v1566;
                                                    precise float v2517 = mad(v1666, (v2152 - v1566), mad(v1639, (v2148 - v1551), (v1637 * (v2146 - v1538))));
                                                    bool v2523 = (abs(mad(v1666, v2514, mad(v1639, v2511, (v1637 * v2509))))) < (v2158 - abs(v2517));
                                                    uint v2537;
                                                    uint v2538;
                                                    if (v2523) {
                                                        precise float v2527 = select((0.0 <= v2517), 1.0, -1.0);
                                                        precise float v2533 = mad(v2514, (v1900 * v2527), mad(v2511, (v1888 * v2527), (v2509 * (v1894 * v2527))));
                                                        v2537 = 4294967295u;
                                                        v2538 = select((0.0 <= v2533), 1u, 0u);
                                                    } else {
                                                        v2537 = v1523;
                                                        v2538 = v2512;
                                                    }
                                                    uint v2541 = select((0u != select(v2523, v2538, 1u)), 0u, v2537);
                                                    if (4294967295u == v2541) {
                                                        v2748 = v2541;
                                                        v2749 = v2504;
                                                        v2750 = v1525;
                                                        v2751 = v1526;
                                                        v2752 = v1527;
                                                        v2753 = 0u;
                                                        v2754 = v2483;
                                                    } else {
                                                        precise float v2545 = 1.0 / v2463;
                                                        precise float v2546 = asfloat(v2484);
                                                        bool v2551 = 0.0 < sqrt(v1577);
                                                        precise float v2557 = saturate(select(((v2453 == 0.0) | (v2545 == 0.0)), 0.0, (v2453 * v2545)));
                                                        precise float v2559 = select(v2551, select(((v2546 == 0.0) | v1613), 0.0, (v2546 * v1580)), 0.0);
                                                        precise float v2560 = saturate(v2559);
                                                        precise float v2561 = select((0.0 < v2463), v2557, 1.0);
                                                        precise float v2562 = 1.0 - v2561;
                                                        precise float v2721;
                                                        precise float v2722;
                                                        precise float v2723;
                                                        precise float v2724;
                                                        if (v1514) {
                                                            if (v1515) {
                                                                if (v1518) {
                                                                    v2721 = v2562;
                                                                    v2722 = 0.0;
                                                                    v2723 = 0.0;
                                                                    v2724 = 0.0;
                                                                } else {
                                                                    precise float v2652 = record((v92 + (v1529 + 152u)));
                                                                    precise float v2660 = mad((v1894 - v1597), v2560, v1597);
                                                                    precise float v2662 = mad((record((v92 + (v1529 + 216u))) - v2652), v2560, v2652);
                                                                    precise float v2663 = (v1519 * v2561) * v2662;
                                                                    precise float v2667 = -trunc((0.159154937 * v2663));
                                                                    precise float v2668 = mad(v2663, 0.159154937, v2667);
                                                                    precise float v2673 = mad((v1888 - v1591), v2560, v1591);
                                                                    precise float v2674 = mad((v1900 - v1603), v2560, v1603);
                                                                    precise float v2677 = (v2668 - round(v2668)) * 6.28318548;
                                                                    precise float v2678 = sin(v2677);
                                                                    precise float v2679 = -select((v1683 | (v2206 == 0.0)), 0.0, (v1637 * v2206));
                                                                    precise float v2683 = cos(v2677);
                                                                    precise float v2684 = v2678 * mad(v2201, v1666, v2679);
                                                                    precise float v2685 = v2678 * mad(v2206, v1639, (-(v1666 * v2196)));
                                                                    precise float v2686 = v2678 * mad(v2196, v1637, (-(v1639 * v2201)));
                                                                    precise float v2696 = mad(v2683, v2660, mad(v2686, v2673, (-(v2684 * v2674))));
                                                                    precise float v2697 = mad(v2683, v2674, mad(v2684, v2660, (-(v2685 * v2673))));
                                                                    precise float v2698 = mad(v2683, v2673, mad(v2685, v2674, (-(v2686 * v2660))));
                                                                    precise float v2713;
                                                                    precise float v2714;
                                                                    precise float v2715;
                                                                    precise float v2716;
                                                                    precise float v2717;
                                                                    v2713 = mad((-v2561), v244, 1.0);
                                                                    v2714 = mad(v2696, v2684, (-(v2698 * v2685)));
                                                                    v2715 = v2674;
                                                                    v2716 = (mad(2.0, mad(v2697, v2685, (-(v2696 * v2686))), v2673));
                                                                    v2717 = (mad(2.0, mad(v2698, v2686, (-(v2697 * v2684))), v2660));
                                                                    precise float v2718 = mad(2.0, v2714, v2715);
                                                                    v2721 = v2713;
                                                                    v2722 = v2718;
                                                                    v2723 = v2716;
                                                                    v2724 = v2717;
                                                                }
                                                            } else {
                                                                precise float v2593 = -select((v1683 | (v2206 == 0.0)), 0.0, (v1637 * v2206));
                                                                precise float v2601 = mad(0.125, v2561, (-trunc((0.125 * v2561))));
                                                                precise float v2603 = mad((v1894 - v1597), v2560, v1597);
                                                                precise float v2606 = (v2601 - round(v2601)) * 6.28318548;
                                                                precise float v2607 = sin(v2606);
                                                                precise float v2608 = mad((v1888 - v1591), v2560, v1591);
                                                                precise float v2609 = mad((v1900 - v1603), v2560, v1603);
                                                                precise float v2610 = cos(v2606);
                                                                precise float v2611 = v2607 * mad(v2201, v1666, v2593);
                                                                precise float v2612 = v2607 * mad(v2206, v1639, (-(v1666 * v2196)));
                                                                precise float v2613 = v2607 * mad(v2196, v1637, (-(v1639 * v2201)));
                                                                precise float v2623 = mad(v2603, v2610, mad(v2613, v2608, (-(v2609 * v2611))));
                                                                precise float v2624 = mad(v2609, v2610, mad(v2603, v2611, (-(v2612 * v2608))));
                                                                precise float v2625 = mad(v2610, v2608, mad(v2609, v2612, (-(v2603 * v2613))));
                                                                precise float v2713;
                                                                precise float v2714;
                                                                precise float v2715;
                                                                precise float v2716;
                                                                precise float v2717;
                                                                v2713 = v2562;
                                                                v2714 = mad(v2623, v2611, (-(v2625 * v2612)));
                                                                v2715 = v2609;
                                                                v2716 = (mad(2.0, mad(v2624, v2612, (-(v2623 * v2613))), v2608));
                                                                v2717 = (mad(2.0, mad(v2625, v2613, (-(v2624 * v2611))), v2603));
                                                                precise float v2718 = mad(2.0, v2714, v2715);
                                                                v2721 = v2713;
                                                                v2722 = v2718;
                                                                v2723 = v2716;
                                                                v2724 = v2717;
                                                            }
                                                        } else {
                                                            precise float v2576 = mad(v2201, v1666, (-select((v1683 | (v2206 == 0.0)), 0.0, (v1637 * v2206))));
                                                            v2721 = mad((-(v2561 * v2561)), v2561, 1.0);
                                                            v2722 = (v250 * mad(v2196, v1637, (-(v1639 * v2201))));
                                                            v2723 = v250 * v2576;
                                                            v2724 = (v250 * mad(v2206, v1639, (-(v1666 * v2196))));
                                                        }
                                                        precise float v2733 = record((v92 + (v1529 + 148u)));
                                                        precise float v2741 = (mad((record((v92 + (v1529 + 212u))) - v2733), v2560, v2733)) * v2721;
                                                        v2748 = v2541;
                                                        v2749 = v2504;
                                                        v2750 = v2741 * v2722;
                                                        v2751 = v2741 * v2724;
                                                        v2752 = v2741 * v2723;
                                                        v2753 = 4294967295u;
                                                        v2754 = v2483;
                                                    }
                                                }
                                            } else {
                                                v2748 = v1523;
                                                v2749 = v1524;
                                                v2750 = v1525;
                                                v2751 = v1526;
                                                v2752 = v1527;
                                                v2753 = 0u;
                                                v2754 = v2439;
                                            }
                                        } else {
                                            v2748 = v1523;
                                            v2749 = v1524;
                                            v2750 = v1525;
                                            v2751 = v1526;
                                            v2752 = v1527;
                                            v2753 = 0u;
                                            v2754 = v2103;
                                        }
                                        v2757 = v2748;
                                        v2758 = v2749;
                                        v2759 = v2750;
                                        v2760 = v2751;
                                        v2761 = v2752;
                                        v2762 = v2753;
                                        v2763 = v2754;
                                    }
                                    bool v2764 = 4294967295u == v2762;
                                    uint v2765 = select(v2764, 4294967295u, v2763);
                                    if (v2764) {
                                        v2776 = v2757;
                                        v2777 = v2758;
                                        v2778 = v90;
                                        v2779 = v91;
                                        v2780 = v2759;
                                        v2781 = v2760;
                                        v2782 = v2761;
                                        v2783 = v2765;
                                        break;
                                    } else {
                                        if (!(int(v1522) < int(1u))) {
                                            uint v2769 = v1522 + 4294967295u;
                                            uint v2770 = v1521 + 1u;
                                            if (v2770 < 4096u) {
                                                v1521 = v2770;
                                                v1522 = v2769;
                                                v1523 = v2757;
                                                v1524 = v2758;
                                                v1525 = v2759;
                                                v1526 = v2760;
                                                v1527 = v2761;
                                                v1528 = v2765;
                                                continue;
                                            } else {
                                                return;
                                            }
                                        }
                                        v2776 = v2757;
                                        v2777 = v2758;
                                        v2778 = v90;
                                        v2779 = v91;
                                        v2780 = v2759;
                                        v2781 = v2760;
                                        v2782 = v2761;
                                        v2783 = 0u;
                                        break;
                                    }
                                }
                                v2787 = v2776;
                                v2788 = v2777;
                                v2789 = v2778;
                                v2790 = v2779;
                                v2791 = v2780;
                                v2792 = v2781;
                                v2793 = v2782;
                                v2794 = v2783;
                            }
                        } else {
                            uint v419 = v417 << 6u;
                            precise float v429 = record((v92 + (v419 + 120u)));
                            precise float v434 = record((v92 + 120u));
                            precise float v439 = record((v92 + (v419 + 104u)));
                            precise float v446 = record((v92 + 104u));
                            precise float v453 = record((v92 + (v419 + 136u)));
                            precise float v458 = record((v92 + 136u));
                            precise float v459 = v429 - v434;
                            precise float v460 = v439 - v446;
                            precise float v462 = v453 - v458;
                            precise float v464 = mad(v462, v462, mad(v460, v460, (v459 * v459)));
                            if (0.100000001 > v464) {
                                v2787 = v88;
                                v2788 = v89;
                                v2789 = v90;
                                v2790 = v91;
                                v2791 = 0.0;
                                v2792 = 0.0;
                                v2793 = 0.0;
                                v2794 = 0u;
                            } else {
                                precise float v467 = rsqrt(v464);
                                precise float v468 = v429 + v434;
                                precise float v469 = v439 + v446;
                                precise float v470 = v453 + v458;
                                precise float v472 = -v434;
                                precise float v474 = -v446;
                                precise float v480 = record((v92 + 108u));
                                precise float v486 = record((v92 + 112u));
                                precise float v492 = record((v92 + 116u));
                                precise float v493 = -v458;
                                bool v496 = v467 == 0.0;
                                precise float v499 = select((v496 | (v459 == 0.0)), 0.0, (v467 * v459));
                                precise float v503 = select((v496 | (v460 == 0.0)), 0.0, (v467 * v460));
                                precise float v509 = record((v92 + 92u));
                                precise float v515 = record((v92 + 96u));
                                precise float v521 = record((v92 + 100u));
                                precise float v526 = select((v496 | (v462 == 0.0)), 0.0, (v467 * v462));
                                precise float v529 = mad(v499, v499, (v503 * v503));
                                precise float v531 = rsqrt(v529);
                                bool v532 = 0.0 <= (mad(mad(v470, 0.5, v493), v526, mad(mad(v469, 0.5, v474), v503, (mad(v468, 0.5, v472) * v499))));
                                bool v533 = 0.00100000005 < v529;
                                precise float v534 = select(v532, 1.0, -1.0);
                                precise float v535 = v492 * v534;
                                precise float v536 = v480 * v534;
                                precise float v537 = v486 * v534;
                                precise float v541 = mad(v536, v526, (-(v535 * v503)));
                                precise float v544 = mad(v535, v499, (-(v537 * v526)));
                                bool v546 = v531 == 0.0;
                                bool v547 = v499 == 0.0;
                                precise float v550 = -v503;
                                precise float v557 = mad(v537, v503, (-(v536 * v499)));
                                precise float v558 = 0.5 * v468;
                                precise float v559 = 0.5 * v470;
                                precise float v561 = select(v533, select((v546 | (v550 == 0.0)), 0.0, (v531 * v550)), 0.0);
                                precise float v563 = mad(v557, v557, mad(v544, v544, (v541 * v541)));
                                precise float v564 = v561 * v526;
                                precise float v565 = select(v533, select((v546 | v547), 0.0, (v531 * v499)), 1.0);
                                precise float v567 = v526 * (-v565);
                                precise float v569 = mad(v565, v499, (-(v561 * v503)));
                                precise float v571 = 0.5 * v469;
                                precise float v589;
                                precise float v590;
                                precise float v591;
                                if (0.00100000005 >= v563) {
                                    v589 = v521;
                                    v590 = v515;
                                    v591 = v509;
                                } else {
                                    precise float v573 = rsqrt(v563);
                                    bool v575 = v573 == 0.0;
                                    v589 = select((v575 | (v557 == 0.0)), 0.0, (v573 * v557));
                                    v590 = select((v575 | (v541 == 0.0)), 0.0, (v573 * v541));
                                    v591 = select((v575 | (v544 == 0.0)), 0.0, (v573 * v544));
                                }
                                precise float v598 = record((v92 + 124u));
                                precise float v604 = record((v92 + 128u));
                                precise float v610 = record((v92 + 132u));
                                uint v611 = v419 + 92u;
                                precise float v613 = mad(v521, v589, mad(v515, v590, (v509 * v591)));
                                precise float v614 = 1.0 / v613;
                                bool v615 = 0.0 > v613;
                                precise float v618 = mad(v610, v589, mad(v604, v590, (v598 * v591)));
                                precise float v623 = select(((v618 == 0.0) | (v614 == 0.0)), 0.0, (v618 * v614));
                                bool v625 = 0.0 > v618;
                                precise float v626 = abs(v623);
                                bool v630 = !(v626 <= 1.0);
                                precise float v633 = asfloat(select(v630, asuint((1.0 / v626)), (2147483647u & asuint(v623))));
                                precise float v634 = v633 * v633;
                                precise float v636 = mad(mad(0.0208350997, v634, -0.0851330012), v634, 0.180141002);
                                precise float v638 = mad(mad(v636, v634, -0.330299497), v634, 0.999866009);
                                bool v642 = 0.0 <= v618;
                                precise float v643 = select(v630, mad((-v633), v638, 1.57079637), (v633 * v638));
                                precise float v645 = select((!(0.0 <= v623)), (-v643), v643);
                                bool v646 = 0.0 == v613;
                                bool v651 = v625 & v615;
                                precise float v652 = select(v651, (-3.14159274 + v645), select((v642 & v615), (3.14159274 + v645), v645));
                                precise float v657 = select((v646 & v642), -3.14159274, select((v646 & v625), 0.0, (-1.57079637 - v652)));
                                precise float v663 = record((v92 + 140u));
                                precise float v669 = record((v92 + 144u));
                                precise float v673 = mad(0.0795774683, v657, (-trunc((0.0795774683 * v657))));
                                precise float v676 = (v673 - round(v673)) * 6.28318548;
                                precise float v677 = sin(v676);
                                bool v681 = (v663 < v669) | (v663 > v669);
                                precise float v682 = cos(v676);
                                precise float v683 = v480 * v677;
                                precise float v684 = v486 * v677;
                                precise float v685 = v492 * v677;
                                precise float v695 = mad(v515, v682, mad(v685, v509, (-(v521 * v683))));
                                precise float v696 = mad(v521, v682, mad(v683, v515, (-(v509 * v684))));
                                precise float v697 = mad(v509, v682, mad(v684, v521, (-(v515 * v685))));
                                precise float v703 = mad(2.0, mad(v696, v684, (-(v695 * v685))), v509);
                                precise float v708 = mad(2.0, mad(v697, v685, (-(v696 * v683))), v515);
                                precise float v709 = mad(2.0, mad(v695, v683, (-(v697 * v684))), v521);
                                precise float v733;
                                if (v663 == v669) {
                                    v733 = v663;
                                } else {
                                    precise float v714 = mad(v657, 0.159154937, (-trunc((0.159154937 * v657))));
                                    precise float v717 = (v714 - round(v714)) * 6.28318548;
                                    precise float v720 = v669 * cos(v717);
                                    precise float v721 = v663 * sin(v717);
                                    precise float v724 = rsqrt(mad(v721, v721, (v720 * v720)));
                                    precise float v725 = v669 * v663;
                                    v733 = select(((v725 == 0.0) | (v724 == 0.0)), 0.0, (v725 * v724));
                                }
                                uint v738 = v92 + (v419 + 108u);
                                precise float v744 = record(v738);
                                precise float v750 = record((v738 + 4u));
                                precise float v756 = record((v738 + 8u));
                                precise float v762 = record((v738 + 12u));
                                uint v764 = v92 + v611;
                                precise float v771 = record(v764);
                                precise float v777 = record((v764 + 4u));
                                precise float v783 = record((v764 + 8u));
                                precise float v789 = record((v764 + 12u));
                                precise float v796 = select((0.0 <= (mad((v559 - v453), v526, mad((v571 - v439), v503, ((v558 - v429) * v499))))), 1.0, -1.0);
                                precise float v797 = v756 * v796;
                                precise float v798 = v744 * v796;
                                precise float v799 = v750 * v796;
                                precise float v804 = mad(v798, v526, (-(v797 * v503)));
                                precise float v806 = mad(v799, v503, (-(v798 * v499)));
                                precise float v808 = mad(v797, v499, (-(v799 * v526)));
                                precise float v811 = mad(v733, v709, (v458 - v559));
                                precise float v813 = mad(v811, v526, (mad(mad(v733, v703, (v446 - v571)), v503, (mad(v733, v708, (v434 - v558)) * v499))));
                                precise float v814 = mad(v806, v806, mad(v808, v808, (v804 * v804)));
                                precise float v833;
                                precise float v834;
                                precise float v835;
                                if (0.00100000005 >= v814) {
                                    v833 = v783;
                                    v834 = v777;
                                    v835 = v771;
                                } else {
                                    precise float v817 = rsqrt(v814);
                                    bool v819 = v817 == 0.0;
                                    v833 = select((v819 | (v806 == 0.0)), 0.0, (v817 * v806));
                                    v834 = select((v819 | (v804 == 0.0)), 0.0, (v817 * v804));
                                    v835 = select((v819 | (v808 == 0.0)), 0.0, (v817 * v808));
                                }
                                uint v838 = v92 + (v419 + 124u);
                                precise float v843 = record(v838);
                                precise float v849 = record((v838 + 4u));
                                precise float v855 = record((v838 + 8u));
                                precise float v861 = record((v838 + 12u));
                                precise float v863 = mad(v783, v833, mad(v777, v834, (v771 * v835)));
                                precise float v864 = 1.0 / v863;
                                bool v865 = 0.0 > v863;
                                precise float v868 = mad(v855, v833, mad(v849, v834, (v843 * v835)));
                                precise float v873 = select(((v868 == 0.0) | (v864 == 0.0)), 0.0, (v868 * v864));
                                bool v875 = 0.0 > v868;
                                precise float v876 = abs(v873);
                                bool v880 = !(v876 <= 1.0);
                                precise float v883 = asfloat(select(v880, asuint((1.0 / v876)), (2147483647u & asuint(v873))));
                                precise float v884 = v883 * v883;
                                precise float v886 = mad(mad(0.0208350997, v884, -0.0851330012), v884, 0.180141002);
                                precise float v888 = mad(mad(v886, v884, -0.330299497), v884, 0.999866009);
                                bool v892 = 0.0 <= v868;
                                precise float v893 = select(v880, mad((-v883), v888, 1.57079637), (v883 * v888));
                                precise float v895 = select((!(0.0 <= v873)), (-v893), v893);
                                bool v896 = 0.0 == v863;
                                bool v901 = v875 & v865;
                                precise float v902 = select(v901, (-3.14159274 + v895), select((v892 & v865), (3.14159274 + v895), v895));
                                precise float v907 = select((v896 & v892), -3.14159274, select((v896 & v875), 0.0, (-1.57079637 - v902)));
                                uint v909 = v92 + (v419 + 140u);
                                precise float v915 = record(v909);
                                precise float v921 = record((v909 + 4u));
                                precise float v924 = mad(0.0795774683, v907, (-trunc((0.0795774683 * v907))));
                                precise float v927 = (v924 - round(v924)) * 6.28318548;
                                precise float v928 = sin(v927);
                                precise float v929 = cos(v927);
                                bool v933 = (v915 < v921) | (v915 > v921);
                                precise float v934 = v744 * v928;
                                precise float v935 = v750 * v928;
                                precise float v936 = v756 * v928;
                                precise float v946 = mad(v777, v929, mad(v936, v771, (-(v783 * v934))));
                                precise float v947 = mad(v783, v929, mad(v934, v777, (-(v771 * v935))));
                                precise float v948 = mad(v771, v929, mad(v935, v783, (-(v777 * v936))));
                                precise float v954 = mad(2.0, mad(v947, v935, (-(v946 * v936))), v771);
                                precise float v959 = mad(2.0, mad(v948, v936, (-(v947 * v934))), v777);
                                precise float v960 = mad(2.0, mad(v946, v934, (-(v948 * v935))), v783);
                                precise float v984;
                                if (v915 == v921) {
                                    v984 = v915;
                                } else {
                                    precise float v965 = mad(v907, 0.159154937, (-trunc((0.159154937 * v907))));
                                    precise float v968 = (v965 - round(v965)) * 6.28318548;
                                    precise float v971 = v921 * cos(v968);
                                    precise float v972 = v915 * sin(v968);
                                    precise float v975 = rsqrt(mad(v972, v972, (v971 * v971)));
                                    precise float v976 = v921 * v915;
                                    v984 = select(((v976 == 0.0) | (v975 == 0.0)), 0.0, (v976 * v975));
                                }
                                precise float v992 = mad(mad(v984, v954, (v789 - v571)), v503, (mad(v984, v959, (v762 - v558)) * v499));
                                precise float v993 = mad(mad(v984, v960, (v861 - v559)), v526, v992);
                                precise float v994 = v813 - v993;
                                precise float v995 = v993 + v813;
                                precise float v996 = v994 * v499;
                                precise float v997 = v994 * v503;
                                precise float v999 = mad(v995, v499, v468) * 0.5;
                                precise float v1000 = v994 * v526;
                                precise float v1002 = mad(v995, v503, v469) * 0.5;
                                precise float v1005 = mad(v995, v526, v470) * 0.5;
                                precise float v1013 = sqrt(mad(v1000, v1000, mad(v997, v997, (v996 * v996))));
                                precise float v1015 = mad(v526, v68, mad(v499, v67, (v503 * v66))) - mad(v526, v1005, mad(v503, v1002, (v499 * v999)));
                                precise float v1016 = 0.5 * v1013;
                                uint v2776;
                                uint v2777;
                                uint v2778;
                                uint v2779;
                                precise float v2780;
                                precise float v2781;
                                precise float v2782;
                                uint v2783;
                                if (abs(v1015) <= v1016) {
                                    precise float v1026 = -v1015;
                                    precise float v1027 = mad(v1026, v499, (v67 - v999));
                                    precise float v1032 = mad(v1026, v503, (v66 - v1002));
                                    precise float v1038 = mad(v1026, v526, (v68 - v1005));
                                    precise float v1040 = mad(v561, v67, (mad(v565, v66, (-mad(v565, v1002, (v561 * v999))))));
                                    precise float v1041 = mad(v569, v68, mad(v567, v67, (v564 * v66))) - mad(v569, v1005, mad(v564, v1002, (v567 * v999)));
                                    precise float v1042 = mad(v1038, v1038, mad(v1032, v1032, (v1027 * v1027)));
                                    bool v1043 = 0.00100000005 < v1042;
                                    precise float v1044 = rsqrt(v1042);
                                    bool v1047 = select(v1043, v1044, 0.0) == 0.0;
                                    precise float v1051 = select(v1043, select((v1047 | (v1032 == 0.0)), 0.0, (v1044 * v1032)), v565);
                                    precise float v1056 = select(v1043, select((v1047 | (v1027 == 0.0)), 0.0, (v1044 * v1027)), v561);
                                    precise float v1061 = select(v1043, select((v1047 | (v1038 == 0.0)), 0.0, (v1044 * v1038)), 0.0);
                                    precise float v1066 = mad(v521, v1061, mad(v515, v1056, (v509 * v1051)));
                                    precise float v1067 = mad(v610, v1061, mad(v604, v1056, (v598 * v1051)));
                                    precise float v1068 = 1.0 / v1066;
                                    bool v1069 = 0.0 > v1066;
                                    precise float v1074 = select(((v1067 == 0.0) | (v1068 == 0.0)), 0.0, (v1067 * v1068));
                                    precise float v1076 = abs(v1074);
                                    bool v1080 = !(v1076 <= 1.0);
                                    precise float v1082 = asfloat(select(v1080, asuint((1.0 / v1076)), (2147483647u & asuint(v1074))));
                                    precise float v1083 = v1082 * v1082;
                                    precise float v1085 = mad(mad(0.0208350997, v1083, -0.0851330012), v1083, 0.180141002);
                                    precise float v1087 = mad(mad(v1085, v1083, -0.330299497), v1083, 0.999866009);
                                    precise float v1092 = select(v1080, mad((-v1082), v1087, 1.57079637), (v1082 * v1087));
                                    precise float v1094 = select((!(0.0 <= v1074)), (-v1092), v1092);
                                    bool v1095 = 0.0 <= v1067;
                                    bool v1099 = 0.0 > v1067;
                                    precise float v1100 = -3.14159274 + v1094;
                                    precise float v1102 = select((v1099 & v1069), v1100, select((v1095 & v1069), (3.14159274 + v1094), v1094));
                                    bool v1103 = 0.0 == v1066;
                                    precise float v1107 = select((v1103 & v1095), 1.57079637, select((v1103 & v1099), -1.57079637, v1102));
                                    precise float v1111 = mad(-0.0795774683, v1107, (-trunc((-0.0795774683 * v1107))));
                                    precise float v1114 = (v1111 - round(v1111)) * 6.28318548;
                                    precise float v1115 = sin(v1114);
                                    precise float v1116 = cos(v1114);
                                    precise float v1117 = v480 * v1115;
                                    precise float v1118 = v492 * v1115;
                                    precise float v1119 = v486 * v1115;
                                    precise float v1129 = mad(v515, v1116, mad(v1118, v509, (-(v521 * v1117))));
                                    precise float v1130 = mad(v509, v1116, mad(v1119, v521, (-(v515 * v1118))));
                                    precise float v1131 = mad(v521, v1116, mad(v1117, v515, (-(v509 * v1119))));
                                    precise float v1137 = mad(2.0, mad(v1130, v1118, (-(v1131 * v1117))), v515);
                                    precise float v1142 = mad(2.0, mad(v1129, v1117, (-(v1130 * v1119))), v521);
                                    precise float v1143 = mad(2.0, mad(v1131, v1119, (-(v1129 * v1118))), v509);
                                    precise float v1167;
                                    if (v681) {
                                        precise float v1149 = mad(v1107, -0.159154937, (-trunc((v1107 * -0.159154937))));
                                        precise float v1152 = (v1149 - round(v1149)) * 6.28318548;
                                        precise float v1155 = v669 * cos(v1152);
                                        precise float v1156 = v663 * sin(v1152);
                                        precise float v1159 = rsqrt(mad(v1156, v1156, (v1155 * v1155)));
                                        precise float v1160 = v669 * v663;
                                        v1167 = select(((v1160 == 0.0) | (v1159 == 0.0)), 0.0, (v1160 * v1159));
                                    } else {
                                        v1167 = v663;
                                    }
                                    precise float v1168 = v1167 * v1137;
                                    precise float v1169 = v1167 * v1142;
                                    precise float v1172 = v1167 * v1143;
                                    precise float v1175 = mad(v783, v1061, mad(v777, v1056, (v771 * v1051)));
                                    precise float v1176 = mad(v855, v1061, mad(v849, v1056, (v843 * v1051)));
                                    precise float v1177 = 1.0 / v1175;
                                    bool v1178 = 0.0 > v1175;
                                    bool v1179 = 0.0 <= v1176;
                                    bool v1180 = 0.0 > v1176;
                                    precise float v1185 = select(((v1176 == 0.0) | (v1177 == 0.0)), 0.0, (v1176 * v1177));
                                    precise float v1187 = abs(v1185);
                                    bool v1191 = !(v1187 <= 1.0);
                                    precise float v1193 = asfloat(select(v1191, asuint((1.0 / v1187)), (2147483647u & asuint(v1185))));
                                    precise float v1194 = v1193 * v1193;
                                    precise float v1196 = mad(mad(0.0208350997, v1194, -0.0851330012), v1194, 0.180141002);
                                    precise float v1198 = mad(mad(v1196, v1194, -0.330299497), v1194, 0.999866009);
                                    precise float v1203 = select(v1191, mad((-v1193), v1198, 1.57079637), (v1193 * v1198));
                                    precise float v1205 = select((!(0.0 <= v1185)), (-v1203), v1203);
                                    bool v1206 = 0.0 == v1175;
                                    precise float v1210 = select((v1179 & v1178), (3.14159274 + v1205), v1205);
                                    bool v1213 = v1206 & v1180;
                                    precise float v1214 = select(v1213, -1.57079637, select((v1180 & v1178), (-3.14159274 + v1205), v1210));
                                    precise float v1216 = select((v1206 & v1179), 1.57079637, v1214);
                                    precise float v1220 = mad(-0.0795774683, v1216, (-trunc((-0.0795774683 * v1216))));
                                    precise float v1223 = (v1220 - round(v1220)) * 6.28318548;
                                    precise float v1224 = sin(v1223);
                                    precise float v1225 = cos(v1223);
                                    precise float v1226 = v744 * v1224;
                                    precise float v1227 = v750 * v1224;
                                    precise float v1228 = v756 * v1224;
                                    precise float v1238 = mad(v777, v1225, mad(v1228, v771, (-(v783 * v1226))));
                                    precise float v1239 = mad(v783, v1225, mad(v1226, v777, (-(v771 * v1227))));
                                    precise float v1240 = mad(v771, v1225, mad(v1227, v783, (-(v777 * v1228))));
                                    precise float v1250 = mad(2.0, mad(v1239, v1227, (-(v1238 * v1228))), v771);
                                    precise float v1251 = mad(2.0, mad(v1238, v1226, (-(v1240 * v1227))), v783);
                                    precise float v1252 = mad(2.0, mad(v1240, v1228, (-(v1239 * v1226))), v777);
                                    precise float v1276;
                                    if (v933) {
                                        precise float v1258 = mad(v1216, -0.159154937, (-trunc((v1216 * -0.159154937))));
                                        precise float v1261 = (v1258 - round(v1258)) * 6.28318548;
                                        precise float v1264 = v921 * cos(v1261);
                                        precise float v1265 = v915 * sin(v1261);
                                        precise float v1268 = rsqrt(mad(v1265, v1265, (v1264 * v1264)));
                                        precise float v1269 = v921 * v915;
                                        v1276 = select(((v1269 == 0.0) | (v1268 == 0.0)), 0.0, (v1269 * v1268));
                                    } else {
                                        v1276 = v915;
                                    }
                                    precise float v1278 = -v1276;
                                    precise float v1285 = v446 + mad(-v1167, v1143, v474);
                                    precise float v1286 = v439 + mad(v1278, v1250, (-v789));
                                    precise float v1289 = v434 + mad(-v1167, v1137, v472);
                                    precise float v1290 = v429 + mad(v1278, v1252, (-v762));
                                    precise float v1293 = v458 + mad(-v1167, v1142, v493);
                                    precise float v1294 = v453 + mad(v1278, v1251, (-v861));
                                    precise float v1298 = 1.0 / v1013;
                                    precise float v1299 = v1015 + v1016;
                                    precise float v1304 = sqrt(mad(v1293, v1293, mad(v1289, v1289, (v1285 * v1285))));
                                    precise float v1311 = sqrt(mad(v1041, v1041, (v1040 * v1040)));
                                    precise float v1313 = select((0.0 < v1013), select(((v1299 == 0.0) | (v1298 == 0.0)), 0.0, (v1299 * v1298)), 0.0);
                                    precise float v1314 = mad(v1313, ((sqrt(mad(v1294, v1294, mad(v1290, v1290, (v1286 * v1286))))) - v1304), v1304);
                                    if (v1311 <= v1314) {
                                        precise float v1319 = v67 - v434;
                                        uint v1320 = asuint(v1319);
                                        precise float v1324 = v66 - v446;
                                        precise float v1327 = v68 - v458;
                                        precise float v1329 = mad((v1005 - v458), v526, mad((v1002 - v446), v503, ((v999 - v434) * v499)));
                                        precise float v1330 = mad(v1327, v526, mad(v1324, v503, (v1319 * v499)));
                                        uint v1334 = 2147483647u & asuint(v1330);
                                        bool v1336 = abs(v1330) < (v1016 - abs(v1329));
                                        uint v1350;
                                        uint v1351;
                                        if (v1336) {
                                            precise float v1340 = select((0.0 <= v1329), 1.0, -1.0);
                                            bool v1347 = 0.0 <= (mad(v1327, (v492 * v1340), mad(v1324, (v480 * v1340), (v1319 * (v486 * v1340)))));
                                            v1350 = 4294967295u;
                                            v1351 = select(v1347, 1u, 0u);
                                        } else {
                                            v1350 = v91;
                                            v1351 = v1320;
                                        }
                                        uint v1354 = select((0u != select(v1336, v1351, 1u)), 0u, v1350);
                                        if (4294967295u == v1354) {
                                            v2776 = v88;
                                            v2777 = v89;
                                            v2778 = v90;
                                            v2779 = v1354;
                                            v2780 = 0.0;
                                            v2781 = 0.0;
                                            v2782 = 0.0;
                                            v2783 = 0u;
                                        } else {
                                            precise float v1360 = v66 - v439;
                                            precise float v1362 = v67 - v429;
                                            uint v1363 = asuint(v1362);
                                            precise float v1366 = v68 - v453;
                                            precise float v1367 = mad((v1005 - v453), v526, mad((v1002 - v439), v503, ((v999 - v429) * v499)));
                                            bool v1373 = (abs(mad(v1366, v526, mad(v1360, v503, (v1362 * v499))))) < (v1016 - abs(v1367));
                                            uint v1387;
                                            uint v1388;
                                            if (v1373) {
                                                precise float v1377 = select((0.0 <= v1367), 1.0, -1.0);
                                                bool v1384 = 0.0 <= (mad(v1366, (v756 * v1377), mad(v1360, (v744 * v1377), (v1362 * (v750 * v1377)))));
                                                v1387 = 4294967295u;
                                                v1388 = select(v1384, 1u, 0u);
                                            } else {
                                                v1387 = v90;
                                                v1388 = v1363;
                                            }
                                            uint v1391 = select((0u != select(v1373, v1388, 1u)), 0u, v1387);
                                            if (4294967295u == v1391) {
                                                v2776 = v88;
                                                v2777 = v89;
                                                v2778 = v1391;
                                                v2779 = v1354;
                                                v2780 = 0.0;
                                                v2781 = 0.0;
                                                v2782 = 0.0;
                                                v2783 = 0u;
                                            } else {
                                                uint v1396 = v92 + (v419 + 148u);
                                                precise float v1401 = record((v92 + 148u));
                                                precise float v1407 = record((v92 + 152u));
                                                precise float v1424 = 1.0 / v1314;
                                                precise float v1425 = asfloat(v1334);
                                                precise float v1445 = saturate(select(((v1311 == 0.0) | (v1424 == 0.0)), 0.0, (v1311 * v1424)));
                                                precise float v1449 = select((0.0 < sqrt(v464)), select(((v1425 == 0.0) | v496), 0.0, (v1425 * v467)), 0.0);
                                                precise float v1450 = saturate(v1449);
                                                precise float v1453 = mad((v750 - v486), v1450, v486);
                                                precise float v1454 = select((0.0 < v1314), v1445, 1.0);
                                                precise float v1455 = (0.785398185 * v250) * v1454;
                                                precise float v1456 = mad((v756 - v492), v1450, v492);
                                                precise float v1459 = v1455 * (mad((record((v1396 + 4u)) - v1407), v1450, v1407));
                                                precise float v1463 = mad(v1459, 0.159154937, (-trunc((0.159154937 * v1459))));
                                                precise float v1467 = (v1463 - round(v1463)) * 6.28318548;
                                                precise float v1468 = sin(v1467);
                                                precise float v1469 = mad((v744 - v480), v1450, v480);
                                                precise float v1470 = cos(v1467);
                                                precise float v1471 = v1468 * mad(v1061, v503, (-(v1051 * v526)));
                                                precise float v1472 = v1468 * (mad(v1056, v526, (-select(((v1061 == 0.0) | v547), 0.0, (v1061 * v499)))));
                                                precise float v1473 = v1468 * mad(v1051, v499, (-(v1056 * v503)));
                                                precise float v1483 = mad(v1470, v1456, mad(v1472, v1453, (-(v1471 * v1469))));
                                                precise float v1484 = mad(v1470, v1453, mad(v1473, v1469, (-(v1472 * v1456))));
                                                precise float v1485 = mad(v1470, v1469, mad(v1471, v1456, (-(v1473 * v1453))));
                                                precise float v1497 = mad((record(v1396) - v1401), v1450, v1401) * mad((-v1454), v244, 1.0);
                                                v2776 = v88;
                                                v2777 = v89;
                                                v2778 = v1391;
                                                v2779 = v1354;
                                                v2780 = (v1497 * (mad(2.0, mad(v1484, v1472, (-(v1485 * v1471))), v1456)));
                                                v2781 = (v1497 * (mad(2.0, mad(v1485, v1473, (-(v1483 * v1472))), v1453)));
                                                v2782 = (v1497 * (mad(2.0, mad(v1483, v1471, (-(v1484 * v1473))), v1469)));
                                                v2783 = 4294967295u;
                                            }
                                        }
                                    } else {
                                        v2776 = v88;
                                        v2777 = v89;
                                        v2778 = v90;
                                        v2779 = v91;
                                        v2780 = 0.0;
                                        v2781 = 0.0;
                                        v2782 = 0.0;
                                        v2783 = 0u;
                                    }
                                } else {
                                    v2776 = v88;
                                    v2777 = v89;
                                    v2778 = v90;
                                    v2779 = v91;
                                    v2780 = 0.0;
                                    v2781 = 0.0;
                                    v2782 = 0.0;
                                    v2783 = 0u;
                                }
                                v2787 = v2776;
                                v2788 = v2777;
                                v2789 = v2778;
                                v2790 = v2779;
                                v2791 = v2780;
                                v2792 = v2781;
                                v2793 = v2782;
                                v2794 = v2783;
                            }
                        }
                    } else {
                        precise float v271 = v66 - record((v92 + 104u));
                        precise float v272 = v67 - record((v92 + 120u));
                        precise float v273 = v68 - record((v92 + 136u));
                        if (v250 < 0.0) {
                            precise float v366 = mad(v273, v273, mad(v272, v272, (v271 * v271)));
                            precise float v367 = sqrt(v366);
                            precise float v368 = rsqrt(v366);
                            precise float v369 = 1.0 / record((v92 + 140u));
                            bool v375 = 0.00000999999975 < v367;
                            bool v378 = v368 == 0.0;
                            precise float v389 = select(((v367 == 0.0) | (v369 == 0.0)), 0.0, (v367 * v369));
                            precise float v398 = record((v92 + 148u)) * (mad((-saturate((v389 * v389))), v244, 1.0));
                            precise float v405 = abs(v250);
                            v2787 = v88;
                            v2788 = v89;
                            v2789 = v90;
                            v2790 = v91;
                            v2791 = (((select(v375, select(((v273 == 0.0) | v378), 0.0, (v273 * v368)), 0.0)) * v398) * v405);
                            v2792 = (((select(v375, select(((v272 == 0.0) | v378), 0.0, (v272 * v368)), 0.0)) * v398) * v405);
                            v2793 = (((select(v375, select(((v271 == 0.0) | v378), 0.0, (v271 * v368)), 0.0)) * v398) * v405);
                            v2794 = 4294967295u;
                        } else {
                            precise float v352;
                            precise float v353;
                            precise float v354;
                            uint v355;
                            if (0.0 <= (mad(record((v92 + 116u)), v273, (mad(record((v92 + 108u)), v271, (record((v92 + 112u)) * v272)))))) {
                                precise float v308 = mad(v273, v273, mad(v272, v272, (v271 * v271)));
                                precise float v309 = sqrt(v308);
                                precise float v310 = rsqrt(v308);
                                precise float v311 = 1.0 / record((v92 + 140u));
                                bool v317 = 0.00000999999975 < v309;
                                bool v320 = v310 == 0.0;
                                precise float v331 = select(((v309 == 0.0) | (v311 == 0.0)), 0.0, (v309 * v311));
                                precise float v340 = record((v92 + 148u)) * (mad((-saturate((v331 * v331))), v244, 1.0));
                                precise float v347 = abs(v250);
                                v352 = (((select(v317, select(((v273 == 0.0) | v320), 0.0, (v273 * v310)), 0.0)) * v340) * v347);
                                v353 = (((select(v317, select(((v272 == 0.0) | v320), 0.0, (v272 * v310)), 0.0)) * v340) * v347);
                                v354 = (((select(v317, select(((v271 == 0.0) | v320), 0.0, (v271 * v310)), 0.0)) * v340) * v347);
                                v355 = 4294967295u;
                            } else {
                                v352 = 0.0;
                                v353 = 0.0;
                                v354 = 0.0;
                                v355 = 0u;
                            }
                            v2787 = v88;
                            v2788 = v89;
                            v2789 = v90;
                            v2790 = v91;
                            v2791 = v352;
                            v2792 = v353;
                            v2793 = v354;
                            v2794 = v355;
                        }
                    }
                } else {
                    v2787 = v88;
                    v2788 = v89;
                    v2789 = v90;
                    v2790 = v91;
                    v2791 = 0.0;
                    v2792 = 0.0;
                    v2793 = 0.0;
                    v2794 = 0u;
                }
                precise float v2819;
                uint v2820;
                precise float v2821;
                precise float v2822;
                if (4294967295u == v2794) {
                    uint v2798 = 1u + v85;
                    precise float v2812;
                    precise float v2813;
                    precise float v2814;
                    if (v191 != 2u) {
                        v2812 = v2791;
                        v2813 = v2792;
                        v2814 = v2793;
                    } else {
                        precise float v2805 = asfloat(h33.Load((144u + select(v29, (v28 << 4u), v36))));
                        precise float v2806 = v2805;
                        v2812 = v2806 * v2791;
                        v2813 = v2806 * v2792;
                        v2814 = v2806 * v2793;
                    }
                    v2819 = v2812 + v84;
                    v2820 = v2798;
                    v2821 = v2813 + v86;
                    v2822 = v2814 + v87;
                } else {
                    v2819 = v84;
                    v2820 = v85;
                    v2821 = v86;
                    v2822 = v87;
                }
                v84 = v2819;
                v85 = v2820;
                v86 = v2821;
                v87 = v2822;
                v88 = v2787;
                v89 = v2788;
                v90 = v2789;
                v91 = v2790;
            }
        }
        v2831 = v84;
        v2832 = v85;
        v2833 = v86;
        v2834 = v87;
    }
    if (0u != v2832) {
        uint4 v2841 = uint4(table_lists.Load3(((v15 >> 5u) << 2u)), 0);
        uint v2842 = v2841.x;
        bool v2843 = int(v2842) < int(0u);
        ByteAddressBuffer h2848 = ResourceDescriptorHeap[min(select(v2843, HEAP_VIEW_SLOT, v2842), NULL_SLOT)];
        uint v2851 = view_shifts.Load((min(v2842, 2097151u) << 2u));
        precise float v2855 = asfloat(h2848.Load((196u + select(v2843, (v2842 << 4u), v2851))));
        precise float v2856 = v2855;
        precise float v2857 = 1.0 / float(v2832);
        RWTexture3D<float4> h2861 = ResourceDescriptorHeap[min(v2841.z, NULL_SLOT)];
        float4 v2862 = h2861[uint3(v17, v19, v21)];
        precise float v2866 = mad(v2833, v2857, v2862.y);
        precise float v2867 = mad(v2831, v2857, v2862.z);
        precise float v2868 = mad(v2834, v2857, v2862.x);
        precise float v2869 = -v2856;
        precise float v2877 = max(min(v2867, v2869), min(max(v2867, v2869), v2856));
        precise float v2881 = max(min(v2868, v2869), min(max(v2868, v2869), v2856));
        h2861[uint3(v17,v19,v21)] = float4(v2881,max(min(v2866, v2869), min(max(v2866, v2869), v2856)),v2877,1.0);
    }
}
