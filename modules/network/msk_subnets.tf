# Private subnets for MSK brokers, one per AZ. Brokers need no internet egress,
# so no NAT gateway or default route is attached.
resource "aws_subnet" "msk_1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.11.0/24"
  availability_zone = "ap-south-1a"

  tags = {
    Name = "k8s-msk-private-subnet-ap-south-1a"
  }
}

resource "aws_subnet" "msk_2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.12.0/24"
  availability_zone = "ap-south-1b"

  tags = {
    Name = "k8s-msk-private-subnet-ap-south-1b"
  }
}

resource "aws_subnet" "msk_3" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.13.0/24"
  availability_zone = "ap-south-1c"

  tags = {
    Name = "k8s-msk-private-subnet-ap-south-1c"
  }
}

resource "aws_route_table" "msk" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "k8s-msk-private-route-table"
  }
}

resource "aws_route_table_association" "msk_1" {
  subnet_id      = aws_subnet.msk_1.id
  route_table_id = aws_route_table.msk.id
}

resource "aws_route_table_association" "msk_2" {
  subnet_id      = aws_subnet.msk_2.id
  route_table_id = aws_route_table.msk.id
}

resource "aws_route_table_association" "msk_3" {
  subnet_id      = aws_subnet.msk_3.id
  route_table_id = aws_route_table.msk.id
}
