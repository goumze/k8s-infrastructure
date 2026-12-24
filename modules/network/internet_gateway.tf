# Internet Gateway
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "fictional-bank-k8s-main-igw"
  }

  depends_on = [aws_vpc.main]
}
