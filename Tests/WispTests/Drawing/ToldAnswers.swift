/// Answers of a real Claude, whose boards come with the voice.
enum ToldAnswers {
    static let handshake = """
    A TCP handshake is three messages that open a connection.
    @board flow "TCP handshake"
    @node a "Client sends SYN" start
    @node b "Server replies SYN-ACK" step
    @edge a b
    @node c "Client sends ACK" step
    @edge b c
    @node d "Connection open" result
    @edge c d
    @focus a
    First the client asks to connect and shares a starting sequence number.
    @focus b
    The server acknowledges that number and sends its own.
    @focus c
    The client acknowledges the server's number.
    @focus d
    Now both sides know the other can send and receive, so data can flow.
    """
    static let war = """
    The war ran from 1939 to 1945, from Poland's invasion to Japan's surrender.
    @board timeline "World War Two"
    @node a "1939: Germany invades Poland" start
    It began when Germany invaded Poland, and Britain and France declared war.
    @node b "1940: France falls" step
    In 1940 France fell, and Britain held out against air attack.
    @node c "1941: Soviet Union invaded" step
    In June 1941 Germany turned on the Soviet Union.
    @node d "1941: Pearl Harbor" step
    That December, Japan attacked Pearl Harbor, bringing America into the war.
    @node e "1942–43: Tide turns" decision
    Midway, El Alamein and Stalingrad turned the tide.
    @node f "1944: D-Day" step
    In June 1944 the Allies landed in Normandy.
    @node g "May 1945: Germany surrenders" result
    Germany surrendered in May 1945.
    """
    static let euclid = """
    It keeps swapping the bigger number for a remainder until nothing is left over.
    @board flow "Euclid's algorithm"
    @node a "Two numbers: a, b" start
    @node b "Is b zero?" decision
    @node c "Replace (a, b) with (b, remainder)" step
    @node d "a is the answer" result
    @edge a b
    You start with two whole numbers and check whether the second is zero.
    @edge b c "no"
    @edge c b
    If not, divide the first by the second, keep the remainder, and repeat.
    @edge b d "yes"
    Once it hits zero, the other number is the greatest common divisor.
    """
    static let quicksort = """
    Quicksort picks one item, splits the rest around it, and repeats.
    @board flow "Quicksort"
    @node a "Take a list" start
    @node b "One item or none?" decision
    @edge a b
    Start with a list, and stop if it has one item or none.
    @node done "Already sorted" result
    @edge b done "yes"
    That tiny list is already in order.
    @node c "Pick a pivot" step
    @edge b c "no"
    Otherwise, choose one item as the pivot, often a random one.
    @node d "Split around pivot" step
    @edge c d
    Move smaller items to its left and larger ones to its right.
    @node e "Pivot is placed" note
    @edge d e
    The pivot is now exactly where it belongs.
    @node f "Sort each side" step
    @edge e f
    @edge f b "repeat"
    Then do the same thing to each side until every piece is tiny.
    @focus d
    For example, with 5, 2, 8, 1 and pivot 5, you get 2 and 1, then 5, then 8.
    """
    static let photosynthesis = """
    Plants use light to turn water and carbon dioxide into sugar and oxygen.
    @board flow "Photosynthesis"
    @node in "Light and water" start
    @node light "Light reactions" step
    @node o "Oxygen released" result
    @node co "Carbon dioxide" start
    @node calvin "Calvin cycle" step
    @node sugar "Sugar" result
    @edge in light
    Inside the leaf's chloroplasts, the green pigment chlorophyll catches light.
    @focus light
    That energy splits water and charges up two carrier molecules.
    @edge light o
    The leftover oxygen goes out into the air.
    @edge light calvin "energy"
    @edge co calvin
    @focus calvin
    Then the Calvin cycle spends that energy building carbon dioxide into sugar.
    @edge calvin sugar
    """
}
